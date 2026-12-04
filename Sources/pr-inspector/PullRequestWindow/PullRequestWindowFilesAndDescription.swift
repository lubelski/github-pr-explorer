import AppKit
import PRInspectorCore
import SwiftUI

// The list of files the Changes tab shows at its leading side, and the description with what
// the author declared beside it, which the Description tab shows.

/// Every changed file by folder, each with its lines added and removed: a column at the Changes
/// tab's leading side, which the Files toggle at the far left of its toolbar shows and hides
/// (Figma row G.4). Choosing a file scrolls the diff to it, turning its kind back on if the
/// toolbar hid it. The file last chosen is marked.
struct PullRequestWindowFilesColumn: View {
    let folders: [PullRequestFileFolder]
    let chosen: String?
    let choose: (ChangedFile) -> Void

    static let folderHeight: CGFloat = 24
    static let fileHeight: CGFloat = 22
    static let verticalPadding: CGFloat = 6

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

/// The description, and what the author declared beside it: labels, linked issues, the
/// milestone and who is assigned. The Description tab shows it.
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
            PullRequestDescription(pullRequest: pullRequest, images: model.descriptionImages, build: model.build)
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
