import CryptoKit
import Foundation

/// What is known about one description image, by `MarkdownImage.key`.
public struct DescriptionImageRecord: Codable, Sendable, Hashable {
    public enum State: Codable, Sendable, Hashable {
        /// Kept on disk as `fileName` in the store's folder.
        case stored(fileName: String, pixelWidth: Int, pixelHeight: Int, bytes: Int)
        /// Not to be had now. Asked again after `retryAt`.
        case failed(reason: String, attempts: Int, retryAt: Date)
    }

    public var state: State
    /// When a description last showed it, or when it was stored. The oldest go first when
    /// the folder is over its size.
    public var lastShownAt: Date

    public init(state: State, lastShownAt: Date) {
        self.state = state
        self.lastShownAt = lastShownAt
    }

    public var bytes: Int {
        if case .stored(_, _, _, let bytes) = state { return bytes }
        return 0
    }
}

/// Description images on disk: one file each, named from its key, and `records.json` beside
/// them. In `~/Library/Application Support/pr-inspector/images/`, next to the index, with
/// the same permissions: the folder is the owner's alone, and so is each file. Tests pass a
/// temporary folder.
///
/// A signed address is never written here, only the key and what was fetched with it.
/// It is not thread-safe on its own: `DescriptionImageFetcher` owns it.
public final class DescriptionImageStore: @unchecked Sendable {
    public static let recordsName = "records.json"
    /// The most the folder holds. Past it, the images shown longest ago are deleted.
    public static let standardByteLimit = 500 * 1024 * 1024

    public static var defaultFolder: URL {
        SupportFolder.defaultFolder.appending(path: "images", directoryHint: .isDirectory)
    }

    public let folder: URL
    public let byteLimit: Int
    private(set) var records: [String: DescriptionImageRecord] = [:]
    private var loaded = false

    public init(folder: URL = DescriptionImageStore.defaultFolder, byteLimit: Int = DescriptionImageStore.standardByteLimit) {
        SupportFolder.refuseTheRealFolderOutsideTheApp(folder)
        self.folder = folder
        self.byteLimit = byteLimit
    }

    public func record(for key: String) -> DescriptionImageRecord? {
        loadIfNeeded()
        return records[key]
    }

    /// Where a stored image's file is.
    public func fileURL(_ fileName: String) -> URL {
        folder.appending(path: fileName)
    }

    /// The file name for a key: a digest of it, so a URL used as a key never becomes a path.
    static func fileName(for key: String, fileExtension: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(digest).\(fileExtension)"
    }

    /// Writes an image's file and its record, then deletes the oldest if the folder is over
    /// its size.
    @discardableResult
    public func store(_ data: Data, for key: String, fileExtension: String, pixelWidth: Int, pixelHeight: Int,
                      at now: Date) throws -> DescriptionImageRecord {
        loadIfNeeded()
        try makeFolder()
        let name = Self.fileName(for: key, fileExtension: fileExtension)
        let url = fileURL(name)
        try data.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let record = DescriptionImageRecord(state: .stored(fileName: name, pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                                                           bytes: data.count), lastShownAt: now)
        records[key] = record
        evictOverLimit()
        try save()
        return record
    }

    /// Notes that an image could not be had, and when to try again: a minute after the first
    /// failure, then four times as long each time, up to a day.
    @discardableResult
    public func fail(_ key: String, reason: String, at now: Date) -> DescriptionImageRecord {
        loadIfNeeded()
        var attempts = 1
        if case .failed(_, let earlier, _)? = records[key]?.state { attempts = earlier + 1 }
        let wait = min(60 * pow(4, Double(attempts - 1)), 24 * 3600)
        let record = DescriptionImageRecord(state: .failed(reason: reason, attempts: attempts, retryAt: now.addingTimeInterval(wait)),
                                            lastShownAt: now)
        records[key] = record
        try? save()
        return record
    }

    /// Notes that descriptions showed these images now, so they are kept longest.
    public func touch(_ keys: [String], at now: Date) {
        loadIfNeeded()
        var changed = false
        for key in keys where records[key] != nil {
            records[key]?.lastShownAt = now
            changed = true
        }
        if changed { try? save() }
    }

    /// Deletes every image whose key is not in `keys`, such as those of pull requests no
    /// longer in the index.
    public func prune(keeping keys: Set<String>) {
        loadIfNeeded()
        let gone = records.keys.filter { !keys.contains($0) }
        guard !gone.isEmpty else { return }
        for key in gone { remove(key) }
        try? save()
    }

    public var totalBytes: Int {
        loadIfNeeded()
        return records.values.reduce(0) { $0 + $1.bytes }
    }

    private func evictOverLimit() {
        var total = records.values.reduce(0) { $0 + $1.bytes }
        guard total > byteLimit else { return }
        for (key, record) in records.filter({ $0.value.bytes > 0 }).sorted(by: { $0.value.lastShownAt < $1.value.lastShownAt }) {
            guard total > byteLimit else { break }
            total -= record.bytes
            remove(key)
        }
    }

    private func remove(_ key: String) {
        if case .stored(let name, _, _, _)? = records[key]?.state {
            try? FileManager.default.removeItem(at: fileURL(name))
        }
        records[key] = nil
    }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        let url = folder.appending(path: Self.recordsName)
        guard let data = try? Data(contentsOf: url),
              let saved = try? PRInspectorJSON.decoder().decode([String: DescriptionImageRecord].self, from: data)
        else { return }
        // A record whose file has gone, as when the folder was cleaned by hand, is forgotten.
        records = saved.filter { _, record in
            guard case .stored(let name, _, _, _) = record.state else { return true }
            return FileManager.default.fileExists(atPath: fileURL(name).path)
        }
    }

    private func save() throws {
        try makeFolder()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let url = folder.appending(path: Self.recordsName)
        try encoder.encode(records).write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
