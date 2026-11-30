import Foundation
import Testing
@testable import PRInspectorCore

/// The diff mode a new pull request window opens in: the one last chosen in any of them.
@Suite struct DiffModeTests {
    /// A suite of its own, never the app's defaults.
    private func isolatedDefaults() -> (UserDefaults, String) {
        let name = "pr-inspector-diff-mode-test-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func nothingChosenOpensTwoUp() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(DiffMode.remembered(in: defaults) == .sideBySide)
    }

    @Test func theLastModeChosenIsTheNextWindowsMode() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        DiffMode.inline.remember(in: defaults)
        #expect(DiffMode.remembered(in: defaults) == .inline)
        #expect(defaults.string(forKey: DiffMode.rememberedKey) == "inline")
        DiffMode.sideBySide.remember(in: defaults)
        #expect(DiffMode.remembered(in: defaults) == .sideBySide)
    }

    @Test func somethingUnreadableOpensTwoUp() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("threeUp", forKey: DiffMode.rememberedKey)
        #expect(DiffMode.remembered(in: defaults) == .sideBySide)
    }
}
