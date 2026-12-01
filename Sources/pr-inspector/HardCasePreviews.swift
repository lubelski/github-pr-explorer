import PRInspectorCore
import SwiftUI

/// Render states against the hard set, `MockWorld.hardCases`: each case in the main window and
/// in its own pull request window, at the window's least, default and greatest widths, so a
/// design pass can be judged on the cases most likely to break it.
///
/// - `hard-<case>-main-<width>`: the main window on the list "Hard cases", every case and no
///   other, with the case selected.
/// - `hard-<case>-window-<width>`: the case's pull request window.
/// - `hard-repositories-main-<width>`: the main window's Pull Requests grouped by repository,
///   each group closed, so a repository of 300 shows beside one of a single pull request.
/// - `hard-<case>-main-breakdown`: the main window at its default width with the size breakdown
///   "Code, tests, docs" on for every repository, so the Size column has a line per kind of file.
///
/// `<case>` is a `MockHardCase` raw value, such as `many-reviewers`, and `<width>` is `least`,
/// `default` or `greatest`. The height is the window's default at every width, so only the
/// width changes. Draw a group of them with a pattern, such as
/// `scripts/render-previews.sh 'hard-*-main-least'`.
@MainActor
enum HardCasePreviews {
    enum Width: String, CaseIterable {
        case least
        case `default`
        case greatest
    }

    /// Neither window has a greatest width of its own, so the greatest drawn is the width of a
    /// window filling a 27-inch 5K display at its default scale, 2,560 points.
    static let greatestWidth: CGFloat = 2560

    static func mainWindowSize(_ width: Width) -> CGSize {
        let size = ListAndDetailsWindowView.defaultSize
        return switch width {
        case .least: CGSize(width: ListAndDetailsWindowView.minimumWidth(showsNavigationList: true), height: size.height)
        case .default: size
        case .greatest: CGSize(width: greatestWidth, height: size.height)
        }
    }

    static func pullRequestWindowSize(_ width: Width) -> CGSize {
        let size = PullRequestWindowView.defaultSize
        return switch width {
        case .least: CGSize(width: PullRequestWindowView.minimumSize.width, height: size.height)
        case .default: size
        case .greatest: CGSize(width: greatestWidth, height: size.height)
        }
    }

    static func states() -> [SettingsPreviews.State] {
        var states: [SettingsPreviews.State] = []
        for width in Width.allCases {
            states.append(SettingsPreviews.State(name: "hard-repositories-main-\(width.rawValue)", size: mainWindowSize(width)) {
                repositories()
            })
        }
        for hardCase in MockHardCase.allCases {
            for width in Width.allCases {
                states.append(SettingsPreviews.State(name: "hard-\(hardCase.rawValue)-main-\(width.rawValue)", size: mainWindowSize(width)) {
                    mainWindow(hardCase)
                })
            }
            states.append(SettingsPreviews.State(name: "hard-\(hardCase.rawValue)-main-breakdown", size: mainWindowSize(.default)) {
                mainWindow(hardCase, sizeBreakdowns: ListAndDetailsPreviews.codeTestsDocs)
            })
            for width in Width.allCases {
                states.append(SettingsPreviews.State(name: "hard-\(hardCase.rawValue)-window-\(width.rawValue)",
                                                     size: pullRequestWindowSize(width)) {
                    pullRequestWindow(hardCase)
                })
            }
        }
        return states
    }

    /// The main window on "Hard cases", with the case selected.
    static func mainWindow(_ hardCase: MockHardCase, sizeBreakdowns: SizeBreakdownChoice = .standard) -> AnyView {
        let world = MockWorld.hardCases
        let selected = world.index.pullRequest(hardCase.reference)
        return ListAndDetailsPreviews.window(
            selected, replacing: false, opener: true,
            navigation: { model in
                model.chooseFilter(MockHardCases.list.id)
                return MainWindowSelection(listID: MockHardCases.list.id, pullRequestID: selected?.id)
            },
            lists: [.everything, MockHardCases.list] + ListsFile.defaults.lists, world: world, sizeBreakdowns: sizeBreakdowns)
    }

    /// The case's own window, in the diff mode a first window opens in.
    static func pullRequestWindow(_ hardCase: MockHardCase) -> AnyView {
        let world = MockWorld.hardCases
        guard let pullRequest = world.index.pullRequest(hardCase.reference) else {
            return AnyView(Text("No pull request for \(hardCase.rawValue)"))
        }
        return PullRequestWindowPreviews.window(pullRequest, mode: .firstChoice, chooseTests: false, world: world)
    }

    /// Pull Requests grouped by repository, most pull requests first, every group closed.
    static func repositories() -> AnyView {
        let arrangement = ListArrangement(grouping: ListGrouping(by: .repository, order: .count, startsOpen: false))
        return ListAndDetailsPreviews.window(nil, replacing: false, opener: true, navigation: nil,
                                             lists: [.everything(arranged: arrangement), MockHardCases.list] + ListsFile.defaults.lists,
                                             world: .hardCases)
    }
}
