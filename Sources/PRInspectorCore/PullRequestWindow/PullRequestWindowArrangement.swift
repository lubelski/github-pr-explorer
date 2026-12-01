import Foundation

// The pull request window as a main area and a sidebar (Figma row G.4): under the header, two
// areas side by side, each with its own strip of tabs, and a handle between them that sets the
// sidebar's width. A tab dragged from one strip to the other lives there. The owner's model, on
// G.3: "it's a toggle-able sidebar, you can chuck tabs into it and now they live there". Which tab
// is where, which is chosen in each, the sidebar's width and whether it shows are window state.

/// One way of looking at a pull request, shown by a tab of its window. There is no main one: "for
/// whatever lens you need right now, we'll try to lift that content up for you", in the owner's
/// words. The five are proposed in F.8 and not yet answered by the owner.
public enum PullRequestWindowLens: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case description
    case changes
    case checks
    case conversation
    case commits

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .description: "Description"
        case .changes: "Changes"
        case .checks: "Checks"
        case .conversation: "Conversation"
        case .commits: "Commits"
        }
    }

    /// What the lens shows, for its tooltip.
    public var meaning: String {
        switch self {
        case .description: "The description the author wrote"
        case .changes: "The changed files and their diff"
        case .checks: "The checks on the latest commit"
        case .conversation: "Comments, reviews, threads on lines, and what happened, oldest first"
        case .commits: "The commits on the branch, oldest first"
        }
    }

    /// Command and this number choose the lens's tab, wherever it lives: 1 to 5, in the order
    /// of `allCases`.
    public var commandNumber: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    /// The count drawn light beside the lens's name: files, checks, comments or commits. Nil for
    /// the description, and where the index does not know it yet.
    public func count(for pr: PullRequest) -> Int? {
        switch self {
        case .description: nil
        case .changes: pr.fileCount
        case .checks: pr.provenance.checks.isFetched ? pr.checks.count : nil
        case .conversation: pr.commentTotal
        case .commits: pr.provenance.files.isFetched ? pr.commits.count : nil
        }
    }
}

/// One of the two areas under the header, each with its own strip of tabs.
public enum PullRequestWindowArea: String, Codable, Sendable, Hashable, CaseIterable {
    /// The area at the leading side, which takes the room the sidebar leaves. It always shows,
    /// and always holds at least one tab.
    case main
    /// The area at the trailing side, which the header's sidebar toggle shows and hides.
    case sidebar

    public var title: String {
        switch self {
        case .main: "main area"
        case .sidebar: "sidebar"
        }
    }
}

/// How a pull request window is arranged: which tabs are in each area and in what order, which
/// is chosen in each, whether the sidebar shows and how wide it is, and whether the Changes tab
/// shows its list of files.
///
/// It is window state, not configuration, as the diff mode is (`DiffMode.remembered`) and as
/// `planning/decided.md` has it for the main window ("Window state is not configuration"): it
/// says where the person left the window, and changes nothing about what the app does. So it is
/// kept in `UserDefaults`, not in the configuration folder, and is not reachable from the command
/// line or MCP. Each window keeps its own while it is open, and a new window opens as the last
/// one was left.
///
/// Every lens is in exactly one area, the main area is never empty, and an empty sidebar does
/// not show. The changes below keep that, and an arrangement read back that breaks it is not
/// used.
public struct PullRequestWindowArrangement: Codable, Sendable, Hashable {
    /// The main area's tabs, in order.
    public private(set) var main: [PullRequestWindowLens]
    /// The sidebar's tabs, in order. Empty only after its last tab was dragged out.
    public private(set) var sidebar: [PullRequestWindowLens]
    public private(set) var mainChoice: PullRequestWindowLens
    /// Nil only while the sidebar is empty.
    public private(set) var sidebarChoice: PullRequestWindowLens?
    public private(set) var showsSidebar: Bool
    /// The sidebar's width as the person left it with the handle, or nil for the width it opens
    /// at (`PullRequestWindowAreaWidths.sidebarFirstWidth`).
    public private(set) var sidebarWidth: Double?
    /// Whether the Changes tab shows its list of files, a column at its leading side. The Files
    /// toggle at the far left of the Changes toolbar shows and hides it.
    public private(set) var showsFiles: Bool

    /// What a window opens as when nothing was left before, as G.4 draws it: Changes, Checks,
    /// Conversation and Commits in the main area with Changes chosen, Description in the sidebar,
    /// and the list of files hidden.
    public static let firstChoice = PullRequestWindowArrangement(
        main: [.changes, .checks, .conversation, .commits], sidebar: [.description],
        mainChoice: .changes, sidebarChoice: .description, showsSidebar: true, sidebarWidth: nil, showsFiles: false)

    /// The tab the sidebar holds when the sidebar toggle shows a sidebar left empty: the one it
    /// holds in a first window.
    public static let sidebarFirstTab = PullRequestWindowLens.description

    private init(main: [PullRequestWindowLens], sidebar: [PullRequestWindowLens], mainChoice: PullRequestWindowLens,
                 sidebarChoice: PullRequestWindowLens?, showsSidebar: Bool, sidebarWidth: Double?, showsFiles: Bool) {
        self.main = main
        self.sidebar = sidebar
        self.mainChoice = mainChoice
        self.sidebarChoice = sidebarChoice
        self.showsSidebar = showsSidebar
        self.sidebarWidth = sidebarWidth
        self.showsFiles = showsFiles
    }

    // MARK: Reading

    public func tabs(in area: PullRequestWindowArea) -> [PullRequestWindowLens] {
        area == .main ? main : sidebar
    }

    public func chosen(in area: PullRequestWindowArea) -> PullRequestWindowLens? {
        area == .main ? mainChoice : sidebarChoice
    }

    public func area(of lens: PullRequestWindowLens) -> PullRequestWindowArea {
        sidebar.contains(lens) ? .sidebar : .main
    }

    public func shows(_ area: PullRequestWindowArea) -> Bool {
        area == .main || showsSidebar
    }

    /// Whether the lens is on screen: chosen in its area, and its area showing.
    public func isVisible(_ lens: PullRequestWindowLens) -> Bool {
        let area = area(of: lens)
        return shows(area) && chosen(in: area) == lens
    }

    /// Whether a tab may be dropped in the area. It may go anywhere, except that the main area's
    /// last tab stays, so the main area is never empty.
    public func canMove(_ lens: PullRequestWindowLens, to area: PullRequestWindowArea) -> Bool {
        !(area == .sidebar && main == [lens])
    }

    // MARK: Changes

    /// Chooses the lens's tab in whichever area holds it. A tab in a hidden sidebar shows the
    /// sidebar, so Command-1 to 5 reach every tab.
    public func choosing(_ lens: PullRequestWindowLens) -> Self {
        var next = self
        if next.area(of: lens) == .sidebar {
            next.sidebarChoice = lens
            next.showsSidebar = true
        } else {
            next.mainChoice = lens
        }
        return next
    }

    /// Moves the tab into the area at a position among that area's tabs as they are drawn, the
    /// tab itself included when it is already there, so a drop just before or after itself
    /// leaves the order as it was. The tab is chosen where it lands, and the area it left chooses
    /// the tab before it, or the first. Nil when refused: the main area's last tab cannot leave.
    ///
    /// The sidebar's last tab may leave. The sidebar then hides, since there is nothing in it to
    /// show, and the sidebar toggle brings it back holding Description (`togglingSidebar`).
    public func moving(_ lens: PullRequestWindowLens, to area: PullRequestWindowArea, at position: Int? = nil) -> Self? {
        guard canMove(lens, to: area) else { return nil }
        var next = self
        let from = self.area(of: lens)
        var source = tabs(in: from)
        guard let index = source.firstIndex(of: lens) else { return nil }
        var target = position ?? tabs(in: area).count
        source.remove(at: index)
        if from == area {
            if index < target { target -= 1 }
            source.insert(lens, at: min(max(target, 0), source.count))
            next.set(source, in: area)
        } else {
            var destination = tabs(in: area)
            destination.insert(lens, at: min(max(target, 0), destination.count))
            next.set(source, in: from)
            next.set(destination, in: area)
            if chosen(in: from) == lens {
                next.choose(source.isEmpty ? nil : source[max(index - 1, 0)], in: from)
            }
        }
        next.choose(lens, in: area)
        if area == .sidebar { next.showsSidebar = true }
        if next.sidebar.isEmpty { next.showsSidebar = false }
        return next
    }

    /// The header's sidebar toggle: hides the sidebar, or shows it. A sidebar left empty comes
    /// back holding Description, taken from the main area, as a first window's does.
    public func togglingSidebar() -> Self {
        showingSidebar(!showsSidebar)
    }

    public func showingSidebar(_ shown: Bool) -> Self {
        if shown, sidebar.isEmpty {
            return moving(Self.sidebarFirstTab, to: .sidebar, at: 0) ?? self
        }
        var next = self
        next.showsSidebar = shown
        return next
    }

    public func showingFiles(_ shown: Bool) -> Self {
        var next = self
        next.showsFiles = shown
        return next
    }

    /// The width the person left the sidebar at with the handle, or nil for its first width.
    public func withSidebarWidth(_ width: Double?) -> Self {
        var next = self
        next.sidebarWidth = width
        return next
    }

    private mutating func set(_ tabs: [PullRequestWindowLens], in area: PullRequestWindowArea) {
        if area == .main { main = tabs } else { sidebar = tabs }
    }

    private mutating func choose(_ lens: PullRequestWindowLens?, in area: PullRequestWindowArea) {
        if area == .main {
            if let lens { mainChoice = lens }
        } else {
            sidebarChoice = lens
        }
    }

    // MARK: Reading back

    private enum CodingKeys: String, CodingKey {
        case main, sidebar, mainChoice, sidebarChoice, showsSidebar, sidebarWidth, showsFiles
    }

    /// Reads an arrangement back, refusing one that breaks the rules above, such as one with a
    /// lens twice, a lens missing, or an empty main area.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let main = try container.decode([PullRequestWindowLens].self, forKey: .main)
        let sidebar = try container.decode([PullRequestWindowLens].self, forKey: .sidebar)
        let mainChoice = try container.decode(PullRequestWindowLens.self, forKey: .mainChoice)
        let sidebarChoice = try container.decodeIfPresent(PullRequestWindowLens.self, forKey: .sidebarChoice)
        let showsSidebar = try container.decode(Bool.self, forKey: .showsSidebar)
        let all = main + sidebar
        let sidebarIsWhole = sidebar.isEmpty ? sidebarChoice == nil && !showsSidebar : sidebarChoice.map(sidebar.contains) == true
        guard !main.isEmpty, all.count == PullRequestWindowLens.allCases.count, Set(all) == Set(PullRequestWindowLens.allCases),
              main.contains(mainChoice), sidebarIsWhole
        else {
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath,
                                                                    debugDescription: "Not an arrangement of every lens"))
        }
        self.init(main: main, sidebar: sidebar, mainChoice: mainChoice, sidebarChoice: sidebarChoice, showsSidebar: showsSidebar,
                  sidebarWidth: try container.decodeIfPresent(Double.self, forKey: .sidebarWidth),
                  showsFiles: try container.decodeIfPresent(Bool.self, forKey: .showsFiles) ?? false)
    }
}

extension PullRequestWindowArrangement {
    /// The `UserDefaults` key for the arrangement last left in any pull request window, beside
    /// the diff mode's (`DiffMode.rememberedKey`). The panels' arrangement, kept under the same
    /// key until the sidebar replaced them, does not read as this one, so a window left that way
    /// opens as a first window.
    public static let rememberedKey = "PullRequestWindow.arrangement"

    /// The arrangement last left, or `firstChoice` when there is none or it cannot be read, as
    /// after a lens is renamed or from before the sidebar.
    public static func remembered(in windowState: UserDefaults) -> PullRequestWindowArrangement {
        guard let data = windowState.data(forKey: rememberedKey),
              let arrangement = try? JSONDecoder().decode(PullRequestWindowArrangement.self, from: data)
        else { return firstChoice }
        return arrangement
    }

    /// Keeps this arrangement for the next window.
    public func remember(in windowState: UserDefaults) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(self) else { return }
        windowState.set(data, forKey: Self.rememberedKey)
    }
}

/// The widths of the two areas, worked out from the width of the window's body.
public enum PullRequestWindowAreaWidths {
    /// The sidebar is never narrower than this, so a description's lines are not cut short.
    public static let sidebarLeast: Double = 260
    /// The main area keeps at least this much beside the sidebar. At the window's least width of
    /// 900 points the sidebar can still be more than 450 points wide.
    public static let mainLeast: Double = 420

    /// The sidebar's width when it opens: about a third of the window, never so narrow that its
    /// lines are short, nor so wide that they are long. The Description panel's width before.
    public static func sidebarFirstWidth(for width: Double) -> Double {
        min(max(width * 0.36, 340), 560)
    }

    /// The sidebar's width in a body this wide, given the width the person left it at, or nil
    /// for the first width. The main area keeps its least before the sidebar keeps its own, and
    /// the handle between them is `handle` wide.
    public static func sidebar(wanted: Double?, in width: Double, handle: Double) -> Double {
        let wanted = max(wanted ?? sidebarFirstWidth(for: width), sidebarLeast)
        let most = width - handle - mainLeast
        return max(min(wanted, most), min(sidebarLeast, max(most, 0)))
    }
}

/// Where a tab being dragged would land.
public enum PullRequestWindowTabDrop {
    /// The position among a strip's tabs, as they are drawn, that a tab dropped at `x` goes to:
    /// before the first tab whose middle is past `x`, or after the last.
    public static func position(atX x: Double, middles: [Double]) -> Int {
        middles.firstIndex { x < $0 } ?? middles.count
    }
}
