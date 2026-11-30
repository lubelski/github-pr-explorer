import Darwin
import Foundation

/// The one-time move of `saved-filters.json`, the lists' file until 2026-11-29, to `lists.json`,
/// with its key `savedFilters` renamed `lists`.
///
/// `prepare(author:)` runs it, so the app does at launch, and `pr-inspector-ctl` and its MCP tools
/// before a change they make, whichever comes first. A command that only reads never moves it:
/// until it is moved, `reload` reads `saved-filters.json` where it is. It follows `SupportFolder`'s shape:
/// the new file is made with one exclusive rename, and when anything is in doubt the earlier file
/// is left where it is and still used.
///
/// - Only `saved-filters.json` there: it is read, checked, rewritten under the new key with
///   every other key kept as it is, checked again against the original, and written as
///   `lists.json`. Then `saved-filters.json` is removed, and both changes are recorded as one
///   version. The earlier file is removed only when History already holds it exactly as it is, so
///   it can always be restored. Without working history it is left, and both files are there.
/// - Both there: `lists.json` is used, `saved-filters.json` is left as it is, never read, and
///   reported as a problem that refuses nothing.
/// - `saved-filters.json` does not validate: nothing is moved or changed. It stays, is still read
///   (the last version that worked is used, as for any refused file), and its problem is shown
///   under its own name. Once it is fixed, the next start moves it.
/// - The move fails part way: `lists.json` is either not there, so `saved-filters.json` is still
///   read and the next start tries again, or it is there whole, beside the earlier file, which is
///   the case above. A half-written `lists.json` cannot happen: it is written to a temporary file
///   first and renamed into place only if no `lists.json` exists.
extension ConfigurationStore {
    /// What `moveEarlierListsFile(author:)` found and did.
    public enum ListsFileMove: Sendable, Hashable {
        /// No `saved-filters.json`. Nothing was done.
        case nothingToMove
        /// Both files are there. `lists.json` is used and `saved-filters.json` is left as it is.
        case bothExist
        /// The lists were moved to `lists.json`. `renamedIDs` maps a list's old id to the one it
        /// was given, for a list whose id was `pull-requests`. `earlierFileKept` is true when
        /// `saved-filters.json` was left because History could not be shown to hold it.
        case moved(lists: Int, renamedIDs: [String: String], earlierFileKept: Bool)
        /// `saved-filters.json` does not validate, for the reason given. It is left as it is and
        /// still read, and the next start tries again.
        case earlierFileHasProblem(String)
        /// The move could not be made, for the reason given. `saved-filters.json` is left as it
        /// is and still read, and the next start tries again.
        case failed(String)

        /// A sentence for a log or a warning, or nil when there is nothing worth saying.
        public var report: String? {
            let earlier = ListsFile.earlierFileName, lists = ListsFile.fileName
            switch self {
            case .nothingToMove: return nil
            case .bothExist:
                return "Both \(earlier) and \(lists) are in the configuration folder. Using \(lists); \(earlier) is left as it is."
            case .moved(let count, let renamed, let kept):
                var text = "Moved the \(count) \(count == 1 ? "list" : "lists") in \(earlier) to \(lists)."
                for (from, to) in renamed.sorted(by: { $0.key < $1.key }) {
                    text += " The list with the id \(from), now the id of Pull Requests, has the id \(to)."
                }
                if kept { text += " \(earlier) is left as it is, because the configuration's history could not be shown to hold it." }
                return text
            case .earlierFileHasProblem(let problem):
                return "\(earlier) was not moved to \(lists), because it has a problem: \(problem). It is still used. Once it is fixed, it is moved."
            case .failed(let reason):
                return "Could not move \(earlier) to \(lists): \(reason). \(earlier) is still used, and the move is tried again next time."
            }
        }
    }

    /// Moves `saved-filters.json` to `lists.json` when it is there and `lists.json` is not. See
    /// the extension's notes for each case. `prepare(author:)` calls it, after recording anything
    /// changed on disk, so the earlier file is in History before it is removed.
    @discardableResult
    func moveEarlierListsFile(author: ChangeAuthor) -> ListsFileMove {
        let manager = FileManager.default
        let earlierName = ListsFile.earlierFileName, listsName = ListsFile.fileName
        guard Self.exists(earlierListsURL) else { return .nothingToMove }
        if Self.exists(listsURL) { return .bothExist }

        let original: Data
        do { original = try Data(contentsOf: earlierListsURL) } catch {
            return .failed("\(earlierName) could not be read: \(error.localizedDescription)")
        }
        let earlier: ListsFile
        do throws(ConfigurationFileError) { earlier = try ListsFile.decodeEarlier(original) } catch {
            return .earlierFileHasProblem(error.description)
        }
        guard let conversion = ListsFile.convertingEarlier(original) else {
            return .failed("\(earlierName) could not be rewritten in the form of \(listsName)")
        }
        // The new file must read as the same lists, and hold every key the earlier one did, the
        // retired ones too, with only the lists' key and a $schema link renamed.
        do throws(ConfigurationFileError) {
            guard try ListsFile.decode(conversion.data) == earlier else {
                return .failed("the rewritten file did not read back as the same lists")
            }
        } catch {
            return .failed("the rewritten file did not read back: \(error.description)")
        }
        guard Self.keepsEverything(original: original, converted: conversion) else {
            return .failed("the rewritten file did not keep every key of \(earlierName)")
        }

        // The earlier file is removed only when History holds it exactly as it is.
        let recorded = historyProblem == nil && history.hasRepository && history.availability() == nil
            && history.contains(earlierName, in: "HEAD")
            && ((try? history.pendingChanges())?.contains { $0.path == earlierName } == false)

        // Written beside it under a temporary name, then renamed into place only if no lists.json
        // has appeared meanwhile, such as from the app and the tool starting together.
        let temporary = folder.appending(path: ".\(listsName).moving-\(UUID().uuidString)")
        do { try conversion.data.write(to: temporary) } catch {
            try? manager.removeItem(at: temporary)
            return .failed("\(listsName) could not be written: \(error.localizedDescription)")
        }
        let failure: Int32? = temporary.withUnsafeFileSystemRepresentation { from in
            listsURL.withUnsafeFileSystemRepresentation { to in
                guard let from, let to else { return EINVAL }
                return renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? nil : errno
            }
        }
        if let failure {
            try? manager.removeItem(at: temporary)
            if Self.exists(listsURL) { return .bothExist }
            return .failed("\(listsName) could not be put in place: \(String(cString: strerror(failure)))")
        }

        var kept = !recorded
        if recorded {
            do { try manager.removeItem(at: earlierListsURL) } catch {
                // Another process may have removed it first. If it is still there, it is left,
                // and the lists are safe in lists.json.
                kept = Self.exists(earlierListsURL)
            }
        }
        let count = earlier.lists.count
        var summary = "Moved \(earlierName) to \(listsName), its key \(ListsFile.earlierListsKey) renamed lists, keeping all \(count) \(count == 1 ? "list" : "lists")"
        for (from, to) in conversion.renamedIDs.sorted(by: { $0.key < $1.key }) {
            summary += "; the list \(from) has the id \(to), as \(from) is now Pull Requests"
        }
        if kept { summary += "; \(earlierName) is left as it is" }
        reload(committingAs: author, summary: summary)
        return .moved(lists: count, renamedIDs: conversion.renamedIDs, earlierFileKept: kept)
    }

    /// Whether the rewritten file holds everything the earlier one did: the same keys with the
    /// same values, except `savedFilters`, now `lists` and the same apart from a renamed id, and a
    /// `$schema` link that named the earlier schema.
    static func keepsEverything(original: Data, converted: ListsFile.EarlierConversion) -> Bool {
        guard let before = (try? JSONSerialization.jsonObject(with: original)) as? [String: Any],
              let after = (try? JSONSerialization.jsonObject(with: converted.data)) as? [String: Any],
              var lists = before[ListsFile.earlierListsKey] as? [Any] else { return false }
        for (position, item) in lists.enumerated() {
            guard var list = item as? [String: Any], let id = list["id"] as? String, let renamed = converted.renamedIDs[id] else { continue }
            list["id"] = renamed
            lists[position] = list
        }
        var expected = before
        expected.removeValue(forKey: ListsFile.earlierListsKey)
        expected["lists"] = lists
        if let link = before[JSONKeyCheck.schemaKey] as? String, link.hasSuffix(ListsFile.earlierSchemaFileName) {
            expected[JSONKeyCheck.schemaKey] = after[JSONKeyCheck.schemaKey]
        }
        return NSDictionary(dictionary: expected).isEqual(to: after)
    }

    /// lstat, so a link at either name counts as being there and is never followed or replaced.
    static func exists(_ url: URL) -> Bool {
        var info = stat()
        return url.withUnsafeFileSystemRepresentation { path in path.map { lstat($0, &info) == 0 } ?? false }
    }

    /// The lists in the file `saved-filters.json` held in a version, in the form of `lists.json`,
    /// for restoring a version from before the move. Nil when the version has no such file.
    func earlierListsFile(in version: String) throws(ConfigurationError) -> Data? {
        guard history.contains(ListsFile.earlierFileName, in: version) else { return nil }
        let text: String
        do { text = try history.git(["show", "\(version):\(ListsFile.earlierFileName)"]) } catch {
            throw ConfigurationError(error.message)
        }
        guard let conversion = ListsFile.convertingEarlier(Data(text.utf8)) else {
            throw ConfigurationError("\(ListsFile.earlierFileName) in version \(version.prefix(7)) cannot be read as lists, so it was not restored.")
        }
        return conversion.data
    }
}
