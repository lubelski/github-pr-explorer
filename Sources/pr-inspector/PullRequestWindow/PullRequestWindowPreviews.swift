import PRInspectorCore
import SwiftUI

/// Render states for the pull request window, drawn offscreen from the mock
/// world: a small pull request, an ordinary one in both modes, a very large one (many files, a
/// long description with images), a folder showing its tests tab, and the window at a narrow,
/// laptop-like width. Then the worked example through each lens, and with its panels in each
/// place: Files docked or floating, Description floating, and both hidden.
///
/// Clicks, keys, hovering and scrolling cannot be drawn offscreen.
@MainActor
enum PullRequestWindowPreviews {
    static let size = CGSize(width: 1440, height: 900)
    static let narrow = CGSize(width: 1024, height: 700)

    static func states() -> [SettingsPreviews.State] {
        let world = MockWorld.standard
        let pullRequests = world.pullRequests
        let example = pullRequests.first { $0.reference == MockWorld.workedExample }
        let small = pullRequests.first { $0.state == .open && $0.files.count == 1 && !$0.body.isEmpty && $0.files[0].patch != nil }
        let manyFiles = pullRequests.first { $0.files.count >= 100 }
        let withTests = pullRequests.first { pullRequest in
            PullRequestFileFolder.group(pullRequest.files).contains { $0.kinds.count >= 2 && $0.kinds.contains { $0.id == "tests" } }
        }

        var states: [SettingsPreviews.State] = []
        func add(_ name: String, _ pullRequest: PullRequest?, size: CGSize = size, mode: DiffMode = .sideBySide,
                 chooseTests: Bool = false, arrangement: PullRequestWindowArrangement = .firstChoice) {
            guard let pullRequest else {
                FileHandle.standardError.write(Data("No mock pull request for \(name)\n".utf8))
                return
            }
            states.append(SettingsPreviews.State(name: name, size: size) {
                window(pullRequest, mode: mode, chooseTests: chooseTests, arrangement: arrangement)
            })
        }
        add("pull-request-window-small", small)
        add("pull-request-window-ordinary", example)
        add("pull-request-window-ordinary-inline", example, mode: .inline)
        add("pull-request-window-large", manyFiles.map { large($0, in: pullRequests) })
        add("pull-request-window-tests-tab", withTests, chooseTests: true)
        add("pull-request-window-narrow", example, size: narrow)
        add("pull-request-window-large-narrow", manyFiles.map { large($0, in: pullRequests) }, size: narrow, mode: .inline)
        let first = PullRequestWindowArrangement.firstChoice
        for lens in PullRequestWindowLens.allCases where lens != .changes {
            add("pull-request-window-\(lens.rawValue)-lens", example, arrangement: first.choosing(lens))
        }
        add("pull-request-window-files-docked", example, arrangement: first.docking(.files))
        add("pull-request-window-files-floating", example, arrangement: first.floating(.files))
        add("pull-request-window-description-floating", example, arrangement: first.floating(.description))
        add("pull-request-window-both-hidden", example, arrangement: first.hiding(.description))
        add("pull-request-window-files-docked-narrow", example, size: narrow, arrangement: first.docking(.files))
        add("pull-request-window-checks-lens-files-floating", example, arrangement: first.choosing(.checks).floating(.files))
        add("pull-request-window-large-files-floating", manyFiles.map { large($0, in: pullRequests) },
            arrangement: first.floating(.files).floating(.description))
        return states
    }

    /// The window for a render, with every diff built before it is drawn, over the standard mock
    /// world unless another is given.
    static func window(_ pullRequest: PullRequest, mode: DiffMode, chooseTests: Bool, world: MockWorld = .standard,
                       arrangement: PullRequestWindowArrangement = .firstChoice) -> AnyView {
        let model = AppModel(index: world.index, now: world.now, build: .preview)
        let diffs = PullRequestWindowDiffs()
        diffs.buildNow(pullRequest)
        var kinds: [String: String] = [:]
        if chooseTests {
            for folder in PullRequestFileFolder.group(pullRequest.files) where folder.kinds.contains(where: { $0.id == "tests" }) {
                kinds[folder.path] = "tests"
            }
        }
        return AnyView(PullRequestWindowView(model: model, pullRequest: pullRequest, diffs: diffs, mode: mode,
                                             arrangement: arrangement, chosenKinds: kinds))
    }

    /// The pull request with the most files, given a long description: the mock world's longest
    /// bodies one after another, images and all. The mock world has no one pull request with
    /// both, and adding one would change what the other renders and the tests draw from, so it is
    /// put together here, for renders only.
    static func large(_ pullRequest: PullRequest, in all: [PullRequest]) -> PullRequest {
        var large = pullRequest
        let longest = all.filter { $0.id != pullRequest.id }.sorted { $0.body.count > $1.body.count }.prefix(4)
        large.body = longest.map(\.body).joined(separator: "\n\n---\n\n")
        return large
    }
}
