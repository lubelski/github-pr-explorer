import Foundation
import PRInspectorCore

/// Where the pull request window writes the diff's settings. `ConfigurationModel` is the one the
/// app uses, so a change from the Changes lens lands in `settings.json` through
/// `ConfigurationStore`, is kept in History as made by a pull request window, and reaches every
/// open window through `AppModel.apply`.
@MainActor
protocol DiffSettingsStore: AnyObject {
    func changeDiffSettings(from old: DiffSettings, to new: DiffSettings)
}

extension ConfigurationModel: DiffSettingsStore {
    /// Writes each setting that changed, one version each, by its key, as `config set` does.
    func changeDiffSettings(from old: DiffSettings, to new: DiffSettings) {
        for (key, value) in Self.diffSettingChanges(from: old, to: new) {
            change { try store.set(key: key, value: value, author: .pullRequestWindow) }
        }
    }

    /// The keys that differ, with their new values as `config set` takes them.
    static func diffSettingChanges(from old: DiffSettings, to new: DiffSettings) -> [(String, String)] {
        var changes: [(String, String)] = []
        if old.hidesWhitespace != new.hidesWhitespace { changes.append(("diffHidesWhitespace", String(new.hidesWhitespace))) }
        if old.marksChangedWords != new.marksChangedWords { changes.append(("diffMarksChangedWords", String(new.marksChangedWords))) }
        if old.graysUnchangedLines != new.graysUnchangedLines { changes.append(("diffGraysUnchangedLines", String(new.graysUnchangedLines))) }
        if old.showsLineNumbers != new.showsLineNumbers { changes.append(("diffShowsLineNumbers", String(new.showsLineNumbers))) }
        if old.codeSize != new.codeSize { changes.append(("diffCodeSize", String(new.codeSize))) }
        if old.lineSpacing != new.lineSpacing { changes.append(("diffLineSpacing", new.lineSpacing.rawValue)) }
        return changes
    }
}
