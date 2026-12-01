import AppKit
import PRInspectorCore
import SwiftUI

/// `--run-layout-workflows [workflow ...]`: plays the layout workflows (`LayoutWorkflow.all`)
/// against the hard set, in windows that are never put on screen, checks the layout after every
/// step, and quits. `scripts/check-layout-workflows.sh` runs it.
///
/// The checks, each on a view marked with `layoutProbe(_:)` or on the system's lists:
///
/// - `clipped`: a marked view runs past the edge of its column, or of the window.
/// - `title-lines`: a marked title takes more than three lines.
/// - `selection-hidden`: the selected row of the list of pull requests is not wholly in view.
///
/// A failure listed in the known file (`--known`) is reported and does not fail the run; any
/// other does, and the run exits 1. `--write-known` writes today's failures into the known file,
/// in place of the entries of the workflows played. `--renders <folder>` also draws every open
/// window after every step. `--list` lists the workflows.
@MainActor
enum LayoutWorkflowRunner {
    static let argument = "--run-layout-workflows"
    /// A title may take this many lines and no more.
    static let maximumTitleLines = 3

    static func run(arguments: [String]) -> Int32 {
        guard let index = arguments.firstIndex(of: argument) else { return 2 }
        var names: [String] = []
        var knownFile: URL?
        var writesKnown = false
        var rendersFolder: URL?
        var rest = arguments.dropFirst(index + 1).makeIterator()
        while let next = rest.next() {
            switch next {
            case "--list":
                for workflow in LayoutWorkflow.all { print("\(workflow.name)\t\(workflow.summary)") }
                return 0
            case "--known":
                guard let path = rest.next() else { return usage("--known needs a file") }
                knownFile = URL(filePath: (path as NSString).expandingTildeInPath)
            case "--write-known":
                writesKnown = true
            case "--renders":
                guard let path = rest.next() else { return usage("--renders needs a folder") }
                rendersFolder = URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory)
            default:
                if next.hasPrefix("--") { return usage("Unknown option \(next)") }
                names.append(next)
            }
        }
        let unknown = names.filter { name in !LayoutWorkflow.all.contains { $0.name == name } }
        if !unknown.isEmpty { return usage("Unknown workflows: \(unknown.joined(separator: ", ")). --list lists them.") }
        if writesKnown && knownFile == nil { return usage("--write-known needs --known <file>") }
        let chosen = LayoutWorkflow.all.filter { names.isEmpty || names.contains($0.name) }
        let known = knownFile.map(KnownFailures.read) ?? KnownFailures(lines: [])
        if let rendersFolder {
            do {
                try FileManager.default.createDirectory(at: rendersFolder, withIntermediateDirectories: true)
            } catch {
                return usage("Could not create \(rendersFolder.path): \(error.localizedDescription)")
            }
        }

        NSApplication.shared.setActivationPolicy(.prohibited)
        // The Settings context fills temporary configuration folders, removed when done.
        defer { SettingsPreviews.removeFolders() }

        var failures: [LayoutFailure] = []
        var steps = 0
        for workflow in chosen {
            print(workflow.name)
            let player = LayoutWorkflowPlayer(workflow: workflow, rendersFolder: rendersFolder)
            let found = player.play { number, step, found in
                steps += 1
                let marks = found.map { known.contains($0) ? "known" : "NEW  " }
                if found.isEmpty {
                    print(String(format: "  %2d ok     %@", number, step.words))
                } else {
                    print(String(format: "  %2d        %@", number, step.words))
                    for (failure, mark) in zip(found, marks) { print("       \(mark) \(failure.invariant) \(failure.subject): \(failure.detail)") }
                }
            }
            failures += found
        }

        let new = failures.filter { !known.contains($0) }
        let played = Set(chosen.map(\.name))
        let cleared = known.entries.filter { played.contains($0.workflow) && !failures.map(\.key).contains($0.key) }
        print("")
        print("\(steps) steps in \(chosen.count) workflows: \(new.count) new failures, \(failures.count - new.count) known.")
        for entry in cleared { print("No longer fails, so it can leave the known list: \(entry.key)") }

        if writesKnown, let knownFile {
            do {
                try known.replacing(workflows: played, with: failures, order: LayoutWorkflow.all.map(\.name)).write(to: knownFile)
                print("Wrote \(failures.count) failures for the workflows played to \(knownFile.path).")
            } catch {
                FileHandle.standardError.write(Data("Could not write \(knownFile.path): \(error.localizedDescription)\n".utf8))
                return 1
            }
            return 0
        }
        for failure in new { FileHandle.standardError.write(Data("New failure: \(failure.line)\n".utf8)) }
        return new.isEmpty ? 0 : 1
    }

    private static func usage(_ problem: String) -> Int32 {
        FileHandle.standardError.write(Data("\(problem)\n".utf8))
        return 2
    }
}

/// One check that failed after one step. `key` names it in the known file; `detail` says what
/// was measured, which may change without the failure being new.
struct LayoutFailure: Hashable {
    var workflow: String
    var step: Int
    var invariant: String
    /// The window and the view, such as `main:details.title`.
    var subject: String
    var detail: String

    var key: String { "\(workflow) \(step) \(invariant) \(subject)" }
    var line: String { "\(key)   # \(detail)" }
}

/// The known file: one failure a line, `<workflow> <step> <invariant> <subject>`, then
/// optionally `# what was measured`. Blank lines and lines starting with `#` are comments.
struct KnownFailures {
    struct Entry {
        var workflow: String
        var key: String
        var line: String
    }

    var header: [String]
    var entries: [Entry]

    init(lines: [String]) {
        header = []
        entries = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let fields = trimmed.split(separator: "#", maxSplits: 1).first.map { $0.split(separator: " ").map(String.init) } ?? []
            if trimmed.isEmpty || trimmed.hasPrefix("#") || fields.count < 4 {
                if entries.isEmpty { header.append(line) }
                continue
            }
            entries.append(Entry(workflow: fields[0], key: fields.prefix(4).joined(separator: " "), line: trimmed))
        }
    }

    static func read(_ url: URL) -> KnownFailures {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        return KnownFailures(lines: text.components(separatedBy: "\n"))
    }

    func contains(_ failure: LayoutFailure) -> Bool {
        entries.contains { $0.key == failure.key }
    }

    /// The entries of the workflows not played, kept, and today's failures for the ones played,
    /// all in the order the workflows run.
    func replacing(workflows played: Set<String>, with failures: [LayoutFailure], order: [String]) -> KnownFailures {
        var replaced = self
        let kept = entries.filter { !played.contains($0.workflow) }
        let fresh = failures.map { Entry(workflow: $0.workflow, key: $0.key, line: $0.line) }
        replaced.entries = order.flatMap { name in
            played.contains(name) ? fresh.filter { $0.workflow == name } : kept.filter { $0.workflow == name }
        }
        return replaced
    }

    func write(to url: URL) throws {
        var lines = header
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        var last: String?
        for entry in entries {
            if entry.workflow != last { lines.append("") }
            lines.append(entry.line)
            last = entry.workflow
        }
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

/// Plays one workflow: the main window and the pull request windows it opens, each in a titled
/// window that is never ordered in, over one model of the hard set.
@MainActor
final class LayoutWorkflowPlayer {
    /// A window the workflow has open, with what it shows.
    @MainActor
    final class Hosted {
        let name: String
        let window: NSWindow
        let hosting: NSHostingView<AnyView>
        let probe = LayoutProbe()

        init(name: String, size: CGSize) {
            self.name = name
            window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            hosting = NSHostingView(rootView: AnyView(EmptyView()))
            // The window's size is the workflow's to set, as a person sets it by dragging.
            hosting.sizingOptions = []
            window.contentView = hosting
        }

        func show(_ view: some View) {
            hosting.rootView = AnyView(view.environment(\.layoutProbe, probe).environment(\.isRenderingPreview, true))
        }

        func close() {
            window.contentView = nil
            window.close()
        }
    }

    /// A pull request window and what can be changed in it from outside.
    @MainActor
    final class PullRequestHosted {
        let hosted: Hosted
        let pullRequest: PullRequest
        let diffs = PullRequestWindowDiffs()
        var mode = DiffMode.firstChoice
        var kinds: [String: PullRequestFileKind] = [:]
        var revision = 0

        init(pullRequest: PullRequest, size: CGSize) {
            self.pullRequest = pullRequest
            hosted = Hosted(name: "pull-request", size: size)
            diffs.buildNow(pullRequest)
        }
    }

    let workflow: LayoutWorkflow
    let rendersFolder: URL?
    let world = MockWorld.hardCases
    let model: AppModel
    let windowSelection: MainWindowSelectionModel
    private var main: Hosted?
    private var pullRequestWindows: [PullRequestHosted] = []

    init(workflow: LayoutWorkflow, rendersFolder: URL?) {
        self.workflow = workflow
        self.rendersFolder = rendersFolder
        model = AppModel(index: world.index, now: world.now, build: .preview)
        model.applySavedFilters([.everything, MockHardCases.list] + ListsFile.defaults.lists)
        windowSelection = MainWindowSelectionModel(model: model)
    }

    /// Plays every step, telling `report` what each found, and returns every failure.
    func play(report: (Int, LayoutWorkflowStep, [LayoutFailure]) -> Void) -> [LayoutFailure] {
        var all: [LayoutFailure] = []
        for (offset, step) in workflow.steps.enumerated() {
            let number = offset + 1
            var found: [LayoutFailure] = []
            if let problem = perform(step) {
                found.append(LayoutFailure(workflow: workflow.name, step: number, invariant: "step", subject: "workflow", detail: problem))
            }
            settle()
            if case .select = step { revealSelectedRow() }
            if case .selectLast = step { revealSelectedRow() }
            found += check(step: number)
            draw(step: number)
            report(number, step, found)
            all += found
        }
        main?.close()
        for window in pullRequestWindows { window.hosted.close() }
        return all
    }

    // MARK: Steps

    /// Does a step. Returns why it could not, or nil.
    private func perform(_ step: LayoutWorkflowStep) -> String? {
        switch step {
        case .openMainWindow(let list, let selecting, let width):
            let id = selecting.flatMap { world.index.pullRequest($0)?.id }
            if selecting != nil && id == nil { return "no pull request \(selecting!)" }
            model.chooseFilter(list)
            windowSelection.show(MainWindowSelection(listID: list, pullRequestID: id))
            let hosted = Hosted(name: "main", size: mainSize(width))
            hosted.show(MainWindowRoot(model: model, windowSelection: windowSelection,
                                       settings: ListAndDetailsPreviews.settingsContext(for: model)))
            main = hosted
        case .resizeMainWindow(let width):
            guard let main else { return "no main window" }
            main.window.setContentSize(mainSize(width))
        case .showNavigationList(let shown):
            windowSelection.setNavigationListShown(shown)
        case .chooseList(let list):
            windowSelection.selectList(list)
        case .select(let reference):
            guard let pullRequest = world.index.pullRequest(reference) else { return "no pull request \(reference)" }
            guard model.arrangedPullRequests().pullRequests.contains(where: { $0.id == pullRequest.id }) else {
                return "\(reference) is not in the list shown"
            }
            windowSelection.selectPullRequest(pullRequest.id)
        case .selectLast:
            let arranged = model.arrangedPullRequests()
            let last = arranged.groups.map { groups in
                groups.last { windowSelection.isGroupOpen($0) }?.pullRequests.last
            } ?? arranged.pullRequests.last
            guard let last else { return "nothing to select" }
            windowSelection.selectPullRequest(last.id)
        case .group(let key, let order, let startsOpen):
            let chosen = model.lists.chosen.id
            let lists = model.savedFilters.map { list in
                guard list.id == chosen else { return list }
                var changed = list
                changed.arrangement.grouping = ListGrouping(by: key, order: order, startsOpen: startsOpen)
                return changed
            }
            model.applySavedFilters(lists)
        case .openGroup(let title):
            guard let group = model.arrangedPullRequests().groups?.first(where: { $0.title == title }) else { return "no group \(title)" }
            windowSelection.setGroup(group, open: true)
        case .narrow(let filter):
            model.applyFilter(filter)
        case .openPullRequestWindow(let reference, let width):
            guard let pullRequest = world.index.pullRequest(reference) else { return "no pull request \(reference)" }
            let opened = PullRequestHosted(pullRequest: pullRequest, size: HardCasePreviews.pullRequestWindowSize(width))
            pullRequestWindows.append(opened)
            showPullRequest(opened)
        case .resizePullRequestWindow(let width):
            guard let last = pullRequestWindows.last else { return "no pull request window" }
            last.hosted.window.setContentSize(HardCasePreviews.pullRequestWindowSize(width))
        case .setDiffMode(let mode):
            guard let last = pullRequestWindows.last else { return "no pull request window" }
            last.mode = mode
            showPullRequest(last)
        case .chooseFileKind(let kind):
            guard let last = pullRequestWindows.last else { return "no pull request window" }
            for folder in PullRequestFileFolder.group(last.pullRequest.files) where folder.kinds.contains(kind) {
                last.kinds[folder.path] = kind
            }
            showPullRequest(last)
        case .closePullRequestWindow:
            guard let last = pullRequestWindows.popLast() else { return "no pull request window" }
            last.hosted.close()
        }
        // The main window is never narrower than its columns need, as the app's is not: showing
        // the navigation list at the least width without it widens the window.
        if let main {
            let least = ListAndDetailsWindowView.minimumWidth(showsNavigationList: windowSelection.showsNavigationList)
            let size = main.window.contentRect(forFrameRect: main.window.frame).size
            if size.width < least { main.window.setContentSize(CGSize(width: least, height: size.height)) }
        }
        return nil
    }

    private func mainSize(_ width: MockWindowWidth) -> CGSize {
        let size = HardCasePreviews.mainWindowSize(width)
        guard width == .least else { return size }
        return CGSize(width: ListAndDetailsWindowView.minimumWidth(showsNavigationList: windowSelection.showsNavigationList), height: size.height)
    }

    /// The pull request window built again, so a mode or a kind chosen from outside takes.
    private func showPullRequest(_ opened: PullRequestHosted) {
        opened.revision += 1
        opened.hosted.show(PullRequestWindowView(model: model, pullRequest: opened.pullRequest, diffs: opened.diffs,
                                                 mode: opened.mode, chosenKinds: opened.kinds)
            .id(opened.revision))
    }

    /// Lets SwiftUI lay out, apply the title bars and fill the lazy stacks, as the renders do.
    private func settle() {
        let windows = [main?.window].compactMap { $0 } + pullRequestWindows.map(\.hosted.window)
        for _ in 0..<6 {
            for window in windows { window.contentView?.layoutSubtreeIfNeeded() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        }
    }

    /// A person selects a row by scrolling to it and clicking it, so the list scrolls the new
    /// selection into view before the checks. A row the list has not loaded yet has an estimated
    /// height until it loads, which moves the rows after it, so it scrolls again until the row
    /// stays in view, as a person keeps scrolling.
    private func revealSelectedRow() {
        guard let main, let list = listTable(in: main) else { return }
        for _ in 0..<4 {
            guard let row = selectedRow(in: list), !isInView(row, of: list) else { return }
            list.scrollRowToVisible(row)
            settle()
        }
    }

    private func isInView(_ row: Int, of list: NSTableView) -> Bool {
        let rect = list.rect(ofRow: row)
        let visible = list.visibleRect
        return rect.minY >= visible.minY - 1 && rect.maxY <= visible.maxY + 1
    }

    /// The row of the system's list that shows the selected pull request, worked out from the
    /// list as the model arranges it: a heading row for each group, then its pull requests if it
    /// is open. The list only marks a row selected once the row is loaded, so its own
    /// `selectedRow` cannot be asked. Nil when nothing is selected, the selection is in a closed
    /// group or not in the list, or the list does not have the rows the model says it has.
    private func selectedRow(in list: NSTableView) -> Int? {
        guard let id = windowSelection.selection.pullRequestID else { return nil }
        let arranged = model.arrangedPullRequests()
        var found: Int?
        var rows = 0
        if let groups = arranged.groups {
            for group in groups {
                rows += 1
                guard windowSelection.isGroupOpen(group) else { continue }
                if let index = group.pullRequests.firstIndex(where: { $0.id == id }) { found = rows + index }
                rows += group.pullRequests.count
            }
        } else {
            found = arranged.pullRequests.firstIndex { $0.id == id }
            rows = arranged.pullRequests.count
        }
        return rows == list.numberOfRows ? found : nil
    }

    // MARK: Checks

    private func check(step: Int) -> [LayoutFailure] {
        var found: [LayoutFailure] = []
        func fail(_ invariant: String, _ hosted: Hosted, _ id: String, _ detail: String) {
            found.append(LayoutFailure(workflow: workflow.name, step: step, invariant: invariant, subject: "\(hosted.name):\(id)", detail: detail))
        }
        let windows = [main].compactMap { $0 } + pullRequestWindows.map(\.hosted)
        for hosted in windows {
            guard let content = hosted.window.contentView else { continue }
            let windowRect = content.convert(content.bounds, to: nil)
            for (mark, item) in hosted.probe.marks.sorted(by: { $0.key < $1.key }) {
                guard let view = item.view, view.window === hosted.window else { continue }
                let rect = view.convert(view.bounds, to: nil)
                guard rect.width > 0, rect.height > 0 else { continue }
                // A row is checked while it is in view: which rows the list has loaded out of view
                // is the list's business. Its subject names the hard case it shows.
                var id = mark
                if let reference = mark.split(separator: ":", maxSplits: 1).last.flatMap({ PullRequestReference(parsing: String($0)) }),
                   mark.hasPrefix(Self.rowMark) {
                    guard !view.visibleRect.isEmpty else { continue }
                    id = Self.rowMark + MockHardCase.name(of: reference)
                }
                let column = column(of: view).map { $0.convert($0.bounds, to: nil).intersection(windowRect) }
                let bounds = column ?? windowRect
                let past = max(bounds.minX - rect.minX, rect.maxX - bounds.maxX)
                if past > 0.5 {
                    let edge = column.map { "its column, \(Int($0.width.rounded())) points wide," } ?? "the window's edge"
                    fail("clipped", hosted, id, "runs \(Int(past.rounded())) points past \(edge) in a window of \(Int(windowRect.width.rounded()))")
                }
                if let lineHeight = item.lineHeight, lineHeight > 0 {
                    let lines = Int((rect.height / lineHeight).rounded())
                    if lines > LayoutWorkflowRunner.maximumTitleLines {
                        fail("title-lines", hosted, id, "\(lines) lines at \(Int(rect.width.rounded())) points wide, in a window of \(Int(windowRect.width.rounded()))")
                    }
                }
            }
        }
        if let main, let list = listTable(in: main), let selected = selectedRow(in: list), !isInView(selected, of: list) {
            let row = list.rect(ofRow: selected)
            let visible = list.visibleRect
            let distance = row.minY < visible.minY ? visible.minY - row.minY : row.maxY - visible.maxY
            fail("selection-hidden", main, "list", "row \(selected + 1) of \(list.numberOfRows) is \(Int(distance.rounded())) points out of view")
        }
        return found
    }

    /// The start of a row's mark, then its pull request: `list.row:acme/web#2238`.
    private static let rowMark = "list.row:"

    /// The split view column a view is in, if it is in one.
    private func column(of view: NSView) -> NSView? {
        var current: NSView? = view
        while let candidate = current, let parent = candidate.superview {
            if parent is NSSplitView { return candidate }
            current = parent
        }
        return nil
    }

    /// The system's list in the main window's second column: the list of pull requests.
    private func listTable(in hosted: Hosted) -> NSTableView? {
        guard let split = Self.descendants(of: hosted.window.contentView).first(where: { $0 is NSSplitView }) as? NSSplitView,
              split.arrangedSubviews.count >= 2
        else { return nil }
        let column = split.arrangedSubviews[split.arrangedSubviews.count - 2]
        return Self.descendants(of: column).first { $0 is NSTableView } as? NSTableView
    }

    private static func descendants(of view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    // MARK: Renders

    private func draw(step: Int) {
        guard let rendersFolder else { return }
        let windows = [main].compactMap { $0 } + pullRequestWindows.map(\.hosted)
        for hosted in windows {
            guard let frame = hosted.window.contentView?.superview else { continue }
            frame.layoutSubtreeIfNeeded()
            frame.displayIfNeeded()
            guard let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { continue }
            frame.cacheDisplay(in: frame.bounds, to: rep)
            let url = rendersFolder.appending(path: String(format: "%@-%02d-%@.png", workflow.name, step, hosted.name))
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
}

/// The main window as the app builds it, at no less than its least size.
private struct MainWindowRoot: View {
    let model: AppModel
    let windowSelection: MainWindowSelectionModel
    let settings: SettingsSheetContext

    var body: some View {
        ListAndDetailsWindowView(model: model, windowSelection: windowSelection, settingsPresenter: SettingsPresenter(),
                                 updater: .unavailable(), settings: settings)
            .frame(minWidth: ListAndDetailsWindowView.minimumWidth(showsNavigationList: windowSelection.showsNavigationList),
                   minHeight: ListAndDetailsWindowView.minimumHeight)
            .environment(\.pullRequestWindowOpener, PullRequestWindowOpener { _ in })
            .environment(\.historyNow, MockWorld.now)
    }
}
