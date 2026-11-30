import Foundation

/// What a star is on. A star is a fact about a thing, the same everywhere in the app, so one
/// list holds stars of every kind, in the order the person gave them.
///
/// Each star in `stars.json` names its kind, so another kind is a new case here and a new value
/// in the file, and the file keeps its shape. A later kind may hold other stars, such as a
/// folder of them one level deep, written `{"kind": "folder", "name": "Work", "stars": [...]}`
/// in the same list. Nothing reads such an entry yet.
public enum StarKind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    /// A repository, matched by `owner/name` ignoring case, as GitHub does.
    case repository
    /// A saved filter, matched by its id. Everything, `everything`, can be starred too.
    case savedFilter

    public var id: String { rawValue }

    public init(from decoder: any Decoder) throws {
        self = try decodeNamedValue(decoder, as: StarKind.self)
    }

    /// What `for` holds, in words, for problems and help.
    public var identityDescription: String {
        switch self {
        case .repository: "a repository written as owner/name, such as acme/api"
        case .savedFilter: "a saved filter's id, such as needs-my-review, or everything"
        }
    }

    /// True when `text` is written the way this kind's identity is.
    public func isValidIdentity(_ text: String) -> Bool {
        switch self {
        case .repository: Repository(fullName: text) != nil && Repository.isPlainName(text)
        case .savedFilter: SavedFilter.isValidID(text)
        }
    }

    /// An identity as typed, with spaces at either end taken off.
    public func normalizedIdentity(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
    }
}

/// One star: a kind and the thing it is on.
public struct Star: Codable, Sendable, Hashable, Identifiable {
    public var kind: StarKind
    /// `owner/name` for a repository, the id for a saved filter. Written `for` in the file.
    public var target: String

    public init(kind: StarKind, target: String) {
        self.kind = kind
        self.target = target
    }

    public static func repository(_ fullName: String) -> Star { Star(kind: .repository, target: fullName) }
    public static func savedFilter(_ id: String) -> Star { Star(kind: .savedFilter, target: id) }

    /// The kind and the identity, ignoring case, as GitHub treats repository names.
    public var id: String { Self.key(kind, target) }

    public static func key(_ kind: StarKind, _ target: String) -> String { "\(kind.rawValue):\(target.lowercased())" }

    enum CodingKeys: String, CodingKey {
        case kind
        case target = "for"
    }
}

/// The stars the configuration folder holds, ready to look up. The order is the file's, which
/// is the favorites' order.
///
/// It is a plain value. The filter language reads it through `FilterContext`, so the filter
/// never depends on the configuration store.
public struct Stars: Sendable, Hashable {
    /// In the file's order.
    public private(set) var entries: [Star]
    private var keys: Set<String>

    public init(_ entries: [Star] = []) {
        self.entries = entries
        self.keys = Set(entries.map(\.id))
    }

    public static let none = Stars()

    public var isEmpty: Bool { entries.isEmpty }

    public func contains(_ kind: StarKind, _ target: String) -> Bool { keys.contains(Star.key(kind, target)) }

    /// True when the repository, `owner/name`, is starred, ignoring case.
    public func isStarred(repository fullName: String) -> Bool { contains(.repository, fullName) }

    public func isStarred(_ repository: Repository) -> Bool { isStarred(repository: repository.fullName) }

    /// True when the saved filter with this id is starred. Everything's id is `everything`.
    public func isStarred(savedFilter id: String) -> Bool { contains(.savedFilter, id) }

    /// The 1-based position of a star, or nil when the thing is not starred.
    public func position(of kind: StarKind, _ target: String) -> Int? {
        entries.firstIndex { $0.id == Star.key(kind, target) }.map { $0 + 1 }
    }

    public func entries(of kind: StarKind) -> [Star] { entries.filter { $0.kind == kind } }

    /// The starred repositories that `watchedRepositories` leaves out, in the stars' order.
    /// Starring never changes what is synced: these are synced only as far as their pull
    /// requests involve the person.
    public func unwatchedRepositories(watched: [String]) -> [String] {
        let watching = Set(watched.map { $0.lowercased() })
        return entries(of: .repository).map(\.target).filter { !watching.contains($0.lowercased()) }
    }
}

/// `stars.json` in the configuration folder.
///
/// It holds `formatVersion` and `stars`, a list in the favorites' order, each with its `kind`
/// and what it is `for`. Moving a favorite is one write and one version. A missing file means
/// no stars, and the app writes none until the first star. A star on a saved filter that no
/// longer exists is not a problem: it is kept, and shows again if the filter comes back. The
/// schema is `schemas/stars.schema.json` in the repository, and a test keeps the two in step.
public struct StarsFile: Codable, Sendable, Hashable {
    public static let currentFormatVersion = 1
    public static let fileName = "stars.json"
    /// The keys the file and each star may hold, for the unknown-key check.
    public static let keys = ["formatVersion", "stars"]
    public static let entryKeys = ["kind", "for"]

    public var formatVersion: Int
    public var stars: [Star]

    public init(formatVersion: Int = currentFormatVersion, stars: [Star] = []) {
        self.formatVersion = formatVersion
        self.stars = stars
    }

    public var lookup: Stars { Stars(stars) }

    static let shape = JSONKeyCheck.Shape.object([
        "formatVersion": .value,
        "stars": .array(.object(["kind": .value, "for": .value])),
    ])

    /// Sorted keys and pretty printed, the same bytes on every run.
    public func encoded() throws -> Data {
        var data = try GitHubPRExplorerJSON.encoder().encode(self)
        data.append(0x0A)
        return data
    }

    /// Reads a stars file. Problems name where in the file and what is wrong.
    public static func decode(_ data: Data, fileName: String = fileName) throws(LayoutFileError) -> StarsFile {
        try JSONKeyCheck.check(data, fileName: fileName, allowed: shape)
        let file: StarsFile
        do {
            file = try GitHubPRExplorerJSON.decoder().decode(StarsFile.self, from: data)
        } catch let error as DecodingError {
            throw LayoutFileError.describe(error, fileName: fileName)
        } catch {
            throw LayoutFileError(fileName: fileName, problem: error.localizedDescription)
        }
        guard file.formatVersion == currentFormatVersion else {
            throw LayoutFileError(fileName: fileName, path: "formatVersion",
                                  problem: "format version \(file.formatVersion) is not one this app reads. It reads version \(currentFormatVersion).")
        }
        var seen: [String: Int] = [:]
        for (position, star) in file.stars.enumerated() {
            if !star.kind.isValidIdentity(star.target) {
                throw LayoutFileError(fileName: fileName, path: "stars[\(position)].for",
                                      problem: "\"\(star.target)\" is not \(star.kind.identityDescription)")
            }
            if let earlier = seen[star.id] {
                throw LayoutFileError(fileName: fileName, path: "stars[\(position)].for",
                                      problem: "\(star.target) is already starred, at stars[\(earlier)]. Keep one of them")
            }
            seen[star.id] = position
        }
        return file
    }
}
