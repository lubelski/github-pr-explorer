import Foundation

/// Keeping the folder's `README.md` current without touching one a person edited.
///
/// The app writes the README when the folder has none. A folder made by an earlier version keeps
/// the text that version wrote, which can name files and commands that are gone. So
/// `prepare(author:)`, which runs at app launch and before a change made through the store,
/// replaces the README when its bytes are exactly a text an earlier version wrote
/// (`ConfigurationReadme.earlierTextDigests`), and records that as a version made by `author`.
/// Any other README, edited or written by someone else, is left as it is. A command that only
/// reads never calls `prepare`, so it never replaces the README.
extension ConfigurationStore {
    public var readmeURL: URL { folder.appending(path: Self.readmeFileName) }

    /// Replaces the README with `ConfigurationReadme.text` when it is a plain file holding exactly
    /// an earlier version's text, and records the change. Returns whether it replaced it.
    @discardableResult
    func updateReadmeFromEarlierVersion(author: ChangeAuthor) -> Bool {
        // A plain file only: a link is never followed or replaced.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: readmeURL.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let data = try? Data(contentsOf: readmeURL),
              ConfigurationReadme.earlierTextDigests.contains(ConfigurationReadme.digest(data))
        else { return false }
        do {
            try Data(ConfigurationReadme.text.utf8).write(to: readmeURL, options: .atomic)
        } catch {
            return false
        }
        reload(committingAs: author, summary: "Updated \(Self.readmeFileName) to the text this version of the app writes, which points at configuration-guide")
        return true
    }
}
