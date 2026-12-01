import Foundation

// The pull request window as lenses (Figma rows F.8, F.14 and F.16): a bar of lenses along the
// top, the chosen one given the room, and two panels, Files and Description, each hidden, docked
// beside the lens or floating over it. What is chosen, and where the panels are, is window state.

/// One way of looking at a pull request, chosen in the bar along the top of its window. There is
/// no main one: "for whatever lens you need right now, we'll try to lift that content up for you",
/// in the owner's words. The five are proposed in F.8 and not yet answered by the owner.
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

/// A panel that sits beside a lens or floats over it.
public enum PullRequestWindowPanel: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    /// Every changed file by folder. Choosing one shows it in the Changes lens.
    case files
    /// The description, beside whichever lens is chosen.
    case description

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .files: "Files"
        case .description: "Description"
        }
    }

    /// Which side of the lens it docks at: Files at the leading side, as a list of files sits
    /// before what it lists, and Description at the trailing side, where it was before lenses.
    public var docksAtLeadingSide: Bool { self == .files }
}

/// Where a panel is: one of three, as the owner asked, "a floating vs docked vs hidden concept".
public enum PullRequestWindowPanelPlace: String, Codable, Sendable, Hashable, CaseIterable {
    case hidden
    /// Beside the lens, taking width from it.
    case docked
    /// Over the lens, which keeps its full width.
    case floating
}

/// Whether a panel shows, and whether it floats. A hidden panel keeps where it was, so the
/// title bar's button brings it back docked or floating, as it was left.
public struct PullRequestWindowPanelState: Codable, Sendable, Hashable {
    public var isShown: Bool
    public var floats: Bool

    public init(isShown: Bool, floats: Bool = false) {
        self.isShown = isShown
        self.floats = floats
    }

    public var place: PullRequestWindowPanelPlace {
        guard isShown else { return .hidden }
        return floats ? .floating : .docked
    }
}

/// How a pull request window is arranged: the lens chosen, and where each panel is.
///
/// It is window state, not configuration, as the diff mode is (`DiffMode.remembered`) and as
/// `planning/decided.md` has it for the main window ("Window state is not configuration"): it
/// says where the person left the window, and changes nothing about what the app does. So it is
/// kept in `UserDefaults`, not in the configuration folder, and is not reachable from the command
/// line or MCP. Each window keeps its own while it is open, and a new window opens as the last
/// one was left.
public struct PullRequestWindowArrangement: Codable, Sendable, Hashable {
    public var lens: PullRequestWindowLens
    public var files: PullRequestWindowPanelState
    public var description: PullRequestWindowPanelState

    public init(lens: PullRequestWindowLens, files: PullRequestWindowPanelState, description: PullRequestWindowPanelState) {
        self.lens = lens
        self.files = files
        self.description = description
    }

    /// What a window opens as when nothing was left before: the changes, with the description
    /// docked beside them and the files hidden, as F.14 draws it. It is the window as it was
    /// before lenses, with the Files popover gone to a panel.
    public static let firstChoice = PullRequestWindowArrangement(
        lens: .changes, files: PullRequestWindowPanelState(isShown: false),
        description: PullRequestWindowPanelState(isShown: true))

    public subscript(panel: PullRequestWindowPanel) -> PullRequestWindowPanelState {
        get {
            switch panel {
            case .files: files
            case .description: description
            }
        }
        set {
            switch panel {
            case .files: files = newValue
            case .description: description = newValue
            }
        }
    }

    public func place(of panel: PullRequestWindowPanel) -> PullRequestWindowPanelPlace { self[panel].place }

    /// Whether the panel is drawn now. The Description panel is not drawn beside the Description
    /// lens, which shows the same thing with the room to read it.
    public func draws(_ panel: PullRequestWindowPanel) -> Bool {
        self[panel].isShown && !(panel == .description && lens == .description)
    }

    /// Whether the title bar's button for the panel does anything now: not Description's while the
    /// Description lens is chosen.
    public func canToggle(_ panel: PullRequestWindowPanel) -> Bool {
        !(panel == .description && lens == .description)
    }

    // MARK: Changes

    /// Shows the panel where it was last, docked or floating.
    public func showing(_ panel: PullRequestWindowPanel) -> Self { changing(panel) { $0.isShown = true } }

    /// The close button: hides the panel, keeping where it was for when it comes back.
    public func hiding(_ panel: PullRequestWindowPanel) -> Self { changing(panel) { $0.isShown = false } }

    /// The title bar's button: hidden to where it was, shown to hidden.
    public func toggling(_ panel: PullRequestWindowPanel) -> Self { changing(panel) { $0.isShown.toggle() } }

    /// The pin: docks the panel beside the lens.
    public func docking(_ panel: PullRequestWindowPanel) -> Self {
        changing(panel) { $0.isShown = true; $0.floats = false }
    }

    /// Detach: floats the panel over the lens.
    public func floating(_ panel: PullRequestWindowPanel) -> Self {
        changing(panel) { $0.isShown = true; $0.floats = true }
    }

    public func choosing(_ lens: PullRequestWindowLens) -> Self {
        var next = self
        next.lens = lens
        return next
    }

    private func changing(_ panel: PullRequestWindowPanel, _ change: (inout PullRequestWindowPanelState) -> Void) -> Self {
        var next = self
        change(&next[panel])
        return next
    }
}

extension PullRequestWindowArrangement {
    /// The `UserDefaults` key for the arrangement last left in any pull request window, beside
    /// the diff mode's (`DiffMode.rememberedKey`).
    public static let rememberedKey = "PullRequestWindow.arrangement"

    /// The arrangement last left, or `firstChoice` when there is none or it cannot be read, as
    /// after a lens is renamed.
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
