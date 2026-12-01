import Foundation

/// A window's width in the renders and the layout workflows: its least, the one it opens at, or
/// the greatest drawn. The app works out the points for each window.
public enum MockWindowWidth: String, CaseIterable, Sendable, Hashable {
    case least
    case `default`
    case greatest
}

/// One thing a person does in a layout workflow. Each acts through the app's models, as the
/// window's own controls do, never by a synthetic click.
public enum LayoutWorkflowStep: Hashable, Sendable {
    /// Opens the main window on a list, such as `hard-cases` or `pull-requests`, at a width,
    /// with a pull request selected or none. The window scrolls to the selection as it opens.
    case openMainWindow(list: String, selecting: PullRequestReference?, width: MockWindowWidth)
    case resizeMainWindow(MockWindowWidth)
    case showNavigationList(Bool)
    /// Chooses a list in the navigation list. It opens with nothing selected.
    case chooseList(String)
    /// Selects a pull request, as a click on its row does. The list scrolls it into view.
    case select(PullRequestReference)
    /// Selects the last pull request of the list as it is arranged, in its last open group when
    /// it is grouped.
    case selectLast
    /// Groups the list shown, as the view editor does.
    case group(by: ListGroupKey, order: ListGroupOrder?, startsOpen: Bool)
    /// Opens a group by its heading, such as `acme/platform`.
    case openGroup(String)
    /// Tries a filter on the list shown, so its header says Edited or Filtered.
    case narrow(PullRequestFilter)
    /// Opens a pull request's own window at a width. A later step acts on the last one opened.
    case openPullRequestWindow(PullRequestReference, width: MockWindowWidth)
    case resizePullRequestWindow(MockWindowWidth)
    case setDiffMode(DiffMode)
    /// Chooses a lens's tab in the pull request window, wherever it lives, as Command-1 to 5 do.
    case chooseLens(PullRequestWindowLens)
    /// Moves a lens's tab to the end of an area's strip, as a drag does.
    case moveTab(PullRequestWindowLens, to: PullRequestWindowArea)
    /// Shows or hides the sidebar, as the header's sidebar toggle does.
    case showSidebar(Bool)
    /// Shows or hides the Changes tab's list of files, as the Files toggle does.
    case showFiles(Bool)
    /// Shows one kind of file alone, by its id in the file kinds, such as `tests`, as the Changes
    /// toolbar's Show Only does.
    case chooseFileKind(String)
    /// Closes the pull request window opened last.
    case closePullRequestWindow

    /// The step in words, for the runner's output.
    public var words: String {
        switch self {
        case .openMainWindow(let list, let selecting, let width):
            "open the main window on \(list) at its \(width.rawValue) width" + (selecting.map { ", \(MockHardCase.name(of: $0)) selected" } ?? "")
        case .resizeMainWindow(let width): "resize the main window to its \(width.rawValue) width"
        case .showNavigationList(let shown): shown ? "show the navigation list" : "hide the navigation list"
        case .chooseList(let list): "choose the list \(list)"
        case .select(let reference): "select \(MockHardCase.name(of: reference))"
        case .selectLast: "select the last pull request"
        case .group(let key, let order, let startsOpen):
            "group by \(key.rawValue)" + (order.map { ", ordered by \($0.rawValue)" } ?? "") + (startsOpen ? "" : ", groups closed")
        case .openGroup(let title): "open the group \(title)"
        case .narrow(let filter): "narrow to \(filter.summary)"
        case .openPullRequestWindow(let reference, let width): "open \(MockHardCase.name(of: reference))'s window at its \(width.rawValue) width"
        case .resizePullRequestWindow(let width): "resize the pull request window to its \(width.rawValue) width"
        case .setDiffMode(let mode): "show the diff \(mode.title.lowercased())"
        case .chooseLens(let lens): "choose the \(lens.title) lens"
        case .moveTab(let lens, let area): "move the \(lens.title) tab to the \(area.title)"
        case .showSidebar(let shown): shown ? "show the sidebar" : "hide the sidebar"
        case .showFiles(let shown): shown ? "show the list of files" : "hide the list of files"
        case .chooseFileKind(let kind): "show only \(kind) in the Changes toolbar"
        case .closePullRequestWindow: "close the pull request window"
        }
    }

}

extension MockHardCase {
    /// The name of the case a pull request shows, such as `many-reviewers`, or else its
    /// reference, such as `globex/billing#88`.
    public static func name(of reference: PullRequestReference) -> String {
        allCases.first { $0.reference == reference }?.rawValue ?? reference.description
    }
}

/// A named sequence of opening, narrowing, resizing and closing, played against the hard set
/// (`MockWorld.hardCases`). Each one has broken a layout, or is likely to. The app's
/// `--run-layout-workflows` plays them in windows that never show, and checks the layout after
/// every step.
public struct LayoutWorkflow: Sendable, Hashable, Identifiable {
    public var name: String
    public var summary: String
    public var steps: [LayoutWorkflowStep]

    public var id: String { name }

    public init(name: String, summary: String, steps: [LayoutWorkflowStep]) {
        self.name = name
        self.summary = summary
        self.steps = steps
    }

    /// Every workflow, in the order the runner plays them.
    public static let all: [LayoutWorkflow] = {
        let hardCases = MockHardCases.list.id
        let pullRequests = SavedFilter.pullRequestsID
        return [
            LayoutWorkflow(
                name: "long-title-at-every-width",
                summary: "The longest title as the main window narrows to its least, loses its navigation list, gets it back and grows to its greatest",
                steps: [
                    .openMainWindow(list: hardCases, selecting: MockHardCase.veryLongTitle.reference, width: .default),
                    .resizeMainWindow(.least),
                    .showNavigationList(false),
                    .resizeMainWindow(.least),
                    .showNavigationList(true),
                    .resizeMainWindow(.greatest),
                ]),
            LayoutWorkflow(
                name: "every-case-in-the-main-window-at-least",
                summary: "Each hard case selected in turn, with the main window at its least width",
                steps: [.openMainWindow(list: hardCases, selecting: nil, width: .least)]
                    + MockHardCase.allCases.map { .select($0.reference) }),
            LayoutWorkflow(
                name: "every-case-in-its-window-at-least",
                summary: "Each hard case's own window opened at its least width, then closed",
                steps: MockHardCase.allCases.flatMap { hardCase -> [LayoutWorkflowStep] in
                    [.openPullRequestWindow(hardCase.reference, width: .least), .closePullRequestWindow]
                }),
            LayoutWorkflow(
                name: "crowded-repository-grouped",
                summary: "Pull Requests grouped by repository, the group of 300 opened, its last row selected, then narrowed and ungrouped",
                steps: [
                    .openMainWindow(list: pullRequests, selecting: nil, width: .default),
                    .group(by: .repository, order: .count, startsOpen: false),
                    .openGroup(MockHardCases.crowdedRepository.fullName),
                    .selectLast,
                    .resizeMainWindow(.least),
                    .group(by: .none, order: nil, startsOpen: true),
                ]),
            LayoutWorkflow(
                name: "narrowing-at-least",
                summary: "A saved list narrowed by author at the least width, so its header carries Edited and its buttons, then another list chosen",
                steps: [
                    .openMainWindow(list: hardCases, selecting: MockHardCase.manyReviewers.reference, width: .least),
                    .narrow(PullRequestFilter([FilterCondition(field: .author, values: [MockCast.samRivera.login])])),
                    .chooseList(pullRequests),
                    .narrow(PullRequestFilter([FilterCondition(field: .repository, values: [MockHardCases.lonelyRepository.fullName])])),
                    .resizeMainWindow(.default),
                ]),
            LayoutWorkflow(
                name: "one-table-description",
                summary: "The description that is one table, in the main window, then in its own window in the sidebar and in the main area, at every width and in both modes",
                steps: [
                    .openMainWindow(list: hardCases, selecting: MockHardCase.descriptionIsOneTable.reference, width: .least),
                    .openPullRequestWindow(MockHardCase.descriptionIsOneTable.reference, width: .least),
                    .chooseLens(.description),
                    .setDiffMode(.inline),
                    .moveTab(.changes, to: .sidebar),
                    .moveTab(.description, to: .main),
                    .resizePullRequestWindow(.default),
                    .resizePullRequestWindow(.greatest),
                    .closePullRequestWindow,
                    .resizeMainWindow(.greatest),
                ]),
            LayoutWorkflow(
                name: "hundreds-of-files-window",
                summary: "The 412-file pull request's Changes tab with its list of files, narrowed, switched to inline, moved into the sidebar, widened, then the sidebar hidden",
                steps: [
                    .openPullRequestWindow(MockHardCase.hundredsOfFiles.reference, width: .default),
                    .chooseLens(.changes),
                    .showFiles(true),
                    .resizePullRequestWindow(.least),
                    .setDiffMode(.inline),
                    .moveTab(.changes, to: .sidebar),
                    .resizePullRequestWindow(.greatest),
                    .showSidebar(false),
                ]),
            LayoutWorkflow(
                name: "repeated-edits-by-kind",
                summary: "The 97 files of repeated edits at the window's least width, its tests and then its docs shown alone",
                steps: [
                    .openPullRequestWindow(MockHardCase.repeatedEditsInTestsAndDocs.reference, width: .least),
                    .chooseLens(.changes),
                    .chooseFileKind("tests"),
                    .chooseFileKind("docs"),
                    .setDiffMode(.inline),
                ]),
            LayoutWorkflow(
                name: "every-lens-at-least",
                summary: "Every lens of the pull requests with the most checks, comments and reviewers, at the window's least width",
                steps: [MockHardCase.dozensOfFailedChecks, .openTenMonths, .manyReviewers].flatMap { hardCase -> [LayoutWorkflowStep] in
                    [.openPullRequestWindow(hardCase.reference, width: .least)]
                        + PullRequestWindowLens.allCases.map { .chooseLens($0) }
                        + [.closePullRequestWindow]
                }),
            LayoutWorkflow(
                name: "stack-step-through",
                summary: "Each part of the stack selected from the bottom, then the main window narrowed",
                steps: [.openMainWindow(list: hardCases, selecting: nil, width: .default)]
                    + MockHardCase.stacked.references.map { .select($0) }
                    + [.resizeMainWindow(.least)]),
        ]
    }()
}
