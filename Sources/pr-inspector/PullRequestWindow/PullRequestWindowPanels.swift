import AppKit
import PRInspectorCore
import SwiftUI

// The pull request window's panels, Files and Description (Figma rows F.14 and F.16). Each is
// hidden, docked beside the lens, or floating over it. A docked panel has two buttons, detach to
// float it and close; a floating one has a pin to dock it again and close. No words: the owner,
// "instead of saying the words we'd have a little [x] a [pin] icon or some such. I've seen
// 'detach' as verb for going from docked to floating". The title bar has a button for each that
// brings it back where it was.

/// A panel's frame: its name and count in small capitals, its two buttons, then what it holds.
struct PullRequestWindowPanelFrame<Content: View>: View {
    let panel: PullRequestWindowPanel
    let count: Int?
    @Binding var arrangement: PullRequestWindowArrangement
    @ViewBuilder let content: () -> Content

    var body: some View {
        let floats = arrangement.place(of: panel) == .floating
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(count.map { "\(panel.title.uppercased()) \u{00B7} \($0)" } ?? panel.title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .kerning(0.4)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if floats {
                    PullRequestWindowPanelButton(symbol: "pin", label: "Pin \(panel.title)",
                                                 help: "Pin: dock \(panel.title) beside the lens") {
                        arrangement = arrangement.docking(panel)
                    }
                } else {
                    PullRequestWindowPanelButton(symbol: "pip.enter", label: "Detach \(panel.title)",
                                                 help: "Detach: float \(panel.title) over the lens, which keeps its full width") {
                        arrangement = arrangement.floating(panel)
                    }
                }
                PullRequestWindowPanelButton(symbol: "xmark", label: "Close \(panel.title)",
                                             help: "Close: hide \(panel.title). Its button in the title bar brings it back") {
                    arrangement = arrangement.hiding(panel)
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(height: PullRequestWindowFilesPanel.headerHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(Style.hairline.opacity(0.7)).frame(height: 1) }
            content()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(panel.title)
    }
}

/// A panel's small icon button, on a faint square as F.16 draws it.
struct PullRequestWindowPanelButton: View {
    let symbol: String
    let label: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 18)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// The title bar's button for a panel: on while the panel shows, and a click brings it back
/// where it was, docked or floating, or hides it. Description's is off and disabled while the
/// Description lens is chosen, which shows the description itself.
struct PullRequestWindowPanelToggle: View {
    let panel: PullRequestWindowPanel
    @Binding var arrangement: PullRequestWindowArrangement

    var body: some View {
        let isShown = Binding(get: { arrangement.draws(panel) },
                              set: { _ in arrangement = arrangement.toggling(panel) })
        Toggle(panel.title, isOn: isShown)
            .toggleStyle(.button)
            .disabled(!arrangement.canToggle(panel))
            .help(help)
    }

    private var help: String {
        guard arrangement.canToggle(panel) else { return "The Description lens shows the description" }
        return arrangement.draws(panel) ? "Hide \(panel.title)" : "Show \(panel.title)"
    }
}

extension View {
    /// A floating panel's card: the surface, rounded, with a hairline edge and a soft shadow, over
    /// the lens.
    func pullRequestWindowFloatingCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return self
            .background(Style.surface)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Style.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 14, y: 4)
    }
}

// MARK: - Files

/// Every changed file by folder, each with its lines added and removed. Choosing one shows the
/// Changes lens at it, with its folder's tab for its kind. The file last chosen is marked.
struct PullRequestWindowFilesPanel: View {
    let folders: [PullRequestFileFolder]
    let chosen: String?
    let choose: (ChangedFile) -> Void

    static let headerHeight: CGFloat = 30
    static let folderHeight: CGFloat = 24
    static let fileHeight: CGFloat = 22
    static let verticalPadding: CGFloat = 6

    /// The panel's whole height, header included, with every file showing: a floating panel is
    /// no taller than this.
    static func height(_ folders: [PullRequestFileFolder]) -> CGFloat {
        headerHeight + verticalPadding * 2
            + folders.reduce(0) { $0 + folderHeight + CGFloat($1.files.count) * fileHeight }
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(folders) { folder in
                    Text(folder.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: Self.folderHeight, maxHeight: Self.folderHeight,
                               alignment: .bottomLeading)
                        .padding(.bottom, 0)
                        .help(folder.title)
                    ForEach(folder.files, id: \.path) { file in
                        fileRow(file, kind: folder.kind(of: file))
                    }
                }
            }
            .padding(.vertical, Self.verticalPadding)
        }
    }

    private func fileRow(_ file: ChangedFile, kind: FileKind?) -> some View {
        let isChosen = file.path == chosen
        return Button { choose(file) } label: {
            HStack(spacing: 6) {
                Text(PullRequestFileFolder.name(of: file.path))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                FileCounts(file: file).font(.system(size: 11))
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .frame(height: Self.fileHeight)
            .background(RoundedRectangle(cornerRadius: 5).fill(isChosen ? Color.primary.opacity(0.09) : .clear))
            .contentShape(Rectangle())
            .padding(.leading, 12)
            .padding(.trailing, 6)
        }
        .buttonStyle(.plain)
        .help(kind.map { "\(file.path), \($0.name.lowercased())" } ?? file.path)
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }
}

// MARK: - Description

/// The Description panel: what the Description lens shows, in a narrower column beside or over
/// another lens. Floating, it is only as tall as it needs to be, and scrolls past that.
struct PullRequestWindowDescriptionPanel: View {
    let model: AppModel
    let pullRequest: PullRequest
    let scrollsOnlyWhenNeeded: Bool

    var body: some View {
        let content = PullRequestWindowDescriptionContent(model: model, pullRequest: pullRequest)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        if scrollsOnlyWhenNeeded {
            ViewThatFits(in: .vertical) {
                content
                ScrollView(.vertical) { content }
            }
        } else {
            ScrollView(.vertical) { content }
        }
    }
}

/// The description, and what the author declared beside it: labels, linked issues, the
/// milestone and who is assigned. The Description lens and the Description panel both show it.
struct PullRequestWindowDescriptionContent: View {
    let model: AppModel
    let pullRequest: PullRequest

    var body: some View {
        let addresses = PullRequestAddresses(pullRequest)
        VStack(alignment: .leading, spacing: 14) {
            if hasDeclarations {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                    if !pullRequest.labels.isEmpty {
                        GridRow {
                            name("Labels")
                            PullRequestWindowWrappingRow(spacing: 4, lineSpacing: 4) {
                                ForEach(pullRequest.labels, id: \.name) { label in
                                    GitHubLink(address: addresses.label(label.name)) {
                                        Text(label.name)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 5)
                                            .frame(height: 16)
                                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
                                    }
                                    .help("Open the open pull requests labeled \(label.name) on GitHub")
                                }
                            }
                        }
                    }
                    if !pullRequest.linkedIssues.isEmpty {
                        GridRow {
                            name("Issues")
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(pullRequest.linkedIssues, id: \.self) { issue in
                                    GitHubLink(address: GitHubAddress.issue(issue.number, in: issue.repository)) {
                                        Text("\(Text(verbatim: issueReference(issue)).foregroundStyle(.secondary)) \(issue.title)")
                                            .lineLimit(2)
                                    }
                                    .help(issue.isClosed ? "Closed. Open it on GitHub" : "Open. Open it on GitHub")
                                }
                            }
                            .font(.system(size: 12))
                        }
                    }
                    if let milestone = pullRequest.milestone {
                        GridRow {
                            name("Milestone")
                            Text(milestone.dueOn.map { "\(milestone.title), due \($0.formatted(date: .abbreviated, time: .omitted))" }
                                 ?? milestone.title)
                                .font(.system(size: 12))
                        }
                    }
                    if !pullRequest.assignees.isEmpty {
                        GridRow {
                            name("Assigned")
                            PullRequestWindowWrappingRow(spacing: 8, lineSpacing: 4) {
                                ForEach(pullRequest.assignees, id: \.login) { person in
                                    GitHubLink(address: GitHubAddress.person(person)) {
                                        Text(model.shorthands.name(forLogin: person.login).text)
                                    }
                                    .help(PullRequestTableDates.person(person))
                                }
                            }
                            .font(.system(size: 12))
                        }
                    }
                }
            }
            PullRequestDescription(pullRequest: pullRequest)
                .font(Style.body)
        }
    }

    private var hasDeclarations: Bool {
        !pullRequest.labels.isEmpty || !pullRequest.linkedIssues.isEmpty || pullRequest.milestone != nil
            || !pullRequest.assignees.isEmpty
    }

    /// "#4790" in the pull request's repository, "acme/web #12" in another.
    private func issueReference(_ issue: LinkedIssue) -> String {
        issue.repository == pullRequest.repository ? "#\(issue.number)" : "\(issue.repository.fullName) #\(issue.number)"
    }

    private func name(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .kerning(0.3)
            .foregroundStyle(.secondary)
            .gridColumnAlignment(.leading)
    }
}
