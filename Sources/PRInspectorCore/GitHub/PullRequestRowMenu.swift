import Foundation

// What a row of the list offers when it is right-clicked (Figma row F.12, "Proposed A"): the
// pull request window and GitHub side by side, then the copy commands, then the other places on
// GitHub. Worked out here, without AppKit, so the order and the words are tested.

/// One command of a row's menu.
public enum PullRequestRowMenuItem: Sendable, Hashable {
    case openInWindow
    case openOnGitHub
    case copy(PullRequestCopyItem)
    case openRepository
    case openChecks
    case openOpenersProfile

    /// The words, for `count` pull requests.
    public func title(count: Int) -> String {
        switch self {
        case .openInWindow: count == 1 ? "Open in Window" : "Open \(count) in Windows"
        case .openOnGitHub: count == 1 ? "Open on GitHub" : "Open \(count) on GitHub"
        case .copy(let item): item.title(count: count)
        case .openRepository: "Open Repository on GitHub"
        case .openChecks: "Open Checks on GitHub"
        case .openOpenersProfile: "Open Opener\u{2019}s Profile on GitHub"
        }
    }

    /// The key it shows, which the File menu's command of the same name answers: Return for the
    /// window, Command-Return for GitHub. Proposed in F.12 and not yet answered by the owner.
    public var key: PullRequestOpenKey? {
        switch self {
        case .openInWindow: .return
        case .openOnGitHub: .commandReturn
        default: nil
        }
    }

    /// The menu for `count` pull requests, in sections. With several, it leaves out what is
    /// about one pull request: its repository, its checks and who opened it.
    public static func sections(count: Int) -> [[PullRequestRowMenuItem]] {
        guard count > 0 else { return [] }
        let opens: [PullRequestRowMenuItem] = [.openInWindow, .openOnGitHub]
        let copies = PullRequestCopyItem.allCases.map(PullRequestRowMenuItem.copy)
        guard count == 1 else { return [opens, copies] }
        return [opens, copies, [.openRepository, .openChecks, .openOpenersProfile]]
    }

    /// The addresses it opens on GitHub, or nil for a command that opens no address.
    public func addresses(_ rows: [PullRequestTableRow]) -> [URL]? {
        switch self {
        case .openInWindow, .copy: nil
        case .openOnGitHub: rows.map(\.addresses.pullRequest)
        case .openRepository: rows.first.map { [$0.addresses.repository] }
        case .openChecks: rows.first.map { [$0.addresses.checks] }
        case .openOpenersProfile: rows.first.map { [$0.addresses.author] }
        }
    }
}

/// The two keys that open a pull request (F.12): Return opens it in a window of its own, and
/// Command-Return opens it on GitHub.
public enum PullRequestOpenKey: Sendable, Hashable {
    case `return`
    case commandReturn
}

/// What a row's copy commands put on the clipboard. Several pull requests are one to a line, in
/// the list's order.
public enum PullRequestCopyItem: String, Sendable, Hashable, CaseIterable {
    /// The pull request's address on GitHub.
    case link
    /// Its branch's name.
    case branchName
    /// Its number, digits only, as a person says it.
    case number

    public func title(count: Int) -> String {
        switch self {
        case .link: count == 1 ? "Copy Link" : "Copy \(count) Links"
        case .branchName: count == 1 ? "Copy Branch Name" : "Copy \(count) Branch Names"
        case .number: count == 1 ? "Copy Number" : "Copy \(count) Numbers"
        }
    }

    public func text(_ rows: [PullRequestTableRow]) -> String {
        rows.map { row in
            switch self {
            case .link: row.addresses.pullRequest.absoluteString
            case .branchName: row.headBranch
            case .number: String(row.reference.number)
            }
        }
        .joined(separator: "\n")
    }
}
