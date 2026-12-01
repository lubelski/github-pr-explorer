import AppKit
import PRInspectorCore
import SwiftUI

// The cells of the list's table (Figma rows F.7 and F.13), one view per column, from a
// `PullRequestTableRow`. Each draws its lines at the heights `PullRequestTableMetrics` gives, so
// the table knows a row's height without drawing it. The table itself, its header and its
// selection are AppKit's (`PullRequestTable`).
//
// What a cell names on GitHub is a link that a Command-click opens (Figma row F.12,
// `listRowLink`): the repository, the number, the branch and its target, each label, the
// author, each face of the reviewers, the checks and the comment total. They look as they did.

private typealias Metrics = PullRequestTableMetrics

// MARK: - Faces

extension PullRequestFace {
    /// Soft, mid-tone colors with white initials, readable in light and dark, so a stack of
    /// faces is told apart without being louder than the title.
    static let colors: [Color] = [
        Color(red: 0.36, green: 0.46, blue: 0.68),
        Color(red: 0.20, green: 0.54, blue: 0.55),
        Color(red: 0.42, green: 0.55, blue: 0.31),
        Color(red: 0.73, green: 0.53, blue: 0.22),
        Color(red: 0.72, green: 0.39, blue: 0.31),
        Color(red: 0.55, green: 0.38, blue: 0.62),
        Color(red: 0.70, green: 0.37, blue: 0.49),
        Color(red: 0.42, green: 0.49, blue: 0.56),
    ]

    var color: Color { Self.colors[colorIndex % Self.colors.count] }
}

/// A face where the index has no picture, since a view never calls the network: a person's
/// initials in a circle, or a team's in a rounded square, as GitHub draws a team.
struct PullRequestFaceView: View {
    let face: PullRequestFace
    var size: CGFloat = PullRequestTableMetrics.face

    var body: some View {
        let shape = face.kind == .team ? AnyShape(RoundedRectangle(cornerRadius: size * 0.26)) : AnyShape(Circle())
        Text(face.initials)
            .font(.system(size: size * (face.initials.count > 1 ? 0.4 : 0.48), weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(width: size, height: size)
            .background(shape.fill(face.color))
            .accessibilityHidden(true)
    }
}

/// Faces that overlap, the first on top. Each cuts a thin gap out of the faces under it, so
/// the edges show on any background, a selected row's tint included. In a row, each face is a
/// link to its `addresses`, in the same order.
struct PullRequestFaceStack: View {
    let faces: [PullRequestFace]
    var addresses: [URL] = []
    var size: CGFloat = PullRequestTableMetrics.face

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(faces.enumerated()), id: \.offset) { position, face in
                PullRequestFaceView(face: face, size: size)
                    .background {
                        (face.kind == .team ? AnyShape(RoundedRectangle(cornerRadius: (size + 3) * 0.26)) : AnyShape(Circle()))
                            .frame(width: size + 3, height: size + 3)
                            .blendMode(.destinationOut)
                    }
                    .listRowLink(addresses.indices.contains(position) ? addresses[position] : nil)
                    .zIndex(Double(faces.count - position))
            }
        }
        .compositingGroup()
    }
}

// MARK: - Pull Request

/// The repository with its number beside it, very light, then the title on up to two lines,
/// then `branch → target`, every time, then the labels on one line, as many as fit and a count
/// of the rest.
struct PullRequestTableTitleCell: View {
    let row: PullRequestTableRow
    let titleLines: Int
    let labelsShown: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if let repository = row.repository {
                    Text(repository.text)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(repository.help ?? "")
                        .listRowLink(row.addresses.repository)
                }
                Text(row.number)
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                    .listRowLink(row.addresses.pullRequest)
            }
            .font(.system(size: 11))
            .frame(height: Metrics.smallLine)

            Text(row.title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(titleLines)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, minHeight: CGFloat(titleLines) * Metrics.titleLine,
                       maxHeight: CGFloat(titleLines) * Metrics.titleLine, alignment: .leading)
                .padding(.top, Metrics.lineGap)
                .help(titleLines < Metrics.titleLineLimit ? "" : row.title)

            // The arrow always shows, and the branch and the target give way evenly around it.
            HStack(spacing: 4) {
                Text(row.headBranch)
                    .truncationMode(.middle)
                    .listRowLink(row.addresses.headBranch)
                Text(verbatim: "\u{2192}")
                    .fixedSize()
                Text(row.baseBranch)
                    .truncationMode(.middle)
                    .listRowLink(row.addresses.baseBranch)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(height: Metrics.smallLine)
            .padding(.top, Metrics.lineGap)
            .help(row.branches)

            if !row.labels.isEmpty {
                PullRequestLabelsLine(labels: row.labels, shown: labelsShown, address: row.addresses.label)
                    .padding(.top, Metrics.labelGap)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Labels as quiet chips. What does not fit says how many it is, and pointing at the line
/// lists them all. In a row, each label shown is a link to its `address`.
struct PullRequestLabelsLine: View {
    let labels: [String]
    let shown: Int
    var address: ((String) -> URL)?

    @MainActor static let font = NSFont.systemFont(ofSize: 10, weight: .medium)
    static let chipPadding: CGFloat = 5
    static let spacing: CGFloat = 4

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(Array(labels.prefix(shown).enumerated()), id: \.offset) { _, label in
                chip(label, hidden: false).listRowLink(address?(label))
            }
            if shown < labels.count { chip("+\(labels.count - shown)", hidden: true) }
        }
        .frame(height: Metrics.labelLine)
        .help(labels.joined(separator: ", "))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Labels: " + labels.joined(separator: ", "))
    }

    private func chip(_ text: String, hidden: Bool) -> some View {
        Text(text)
            .font(Font(Self.font))
            .foregroundStyle(hidden ? .tertiary : .secondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Self.chipPadding)
            .frame(height: Metrics.labelLine)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
    }

    /// How many labels fit in `width`, with room left for the count of the rest when some do
    /// not. At least one, which is cut if it must be.
    @MainActor static func fitting(_ labels: [String], width: CGFloat) -> Int {
        func chipWidth(_ text: String) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: font]).width) + chipPadding * 2
        }
        let widths = labels.map(chipWidth)
        if widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1)) <= width { return labels.count }
        var used: CGFloat = 0
        for (position, chip) in widths.enumerated() {
            let more = chipWidth("+\(labels.count - position - 1)") + spacing
            if used + chip + more > width { return max(1, position) }
            used += chip + spacing
        }
        return labels.count
    }
}

// MARK: - Size

/// The size, as one total or as a breakdown (Figma row F.13). By default one line: a small code
/// mark, then files, lines added and lines removed, each in a slot of its own so the numbers line
/// up down the column ("Proposed A"). With a breakdown on, a line for each kind of file with its
/// icon, then a thin rule, then the sum with no icon ("Proposed B", from the owner's sketch). One
/// kind's line is the sum, so it stands alone.
struct PullRequestTableSizeCell: View {
    let row: PullRequestTableRow

    /// The slots, left to right: the icon, files, lines added, lines removed.
    static let iconWidth: CGFloat = 16
    static let filesWidth: CGFloat = 28
    static let countWidth: CGFloat = 44

    var body: some View {
        Group {
            if row.sizeLines.count > 1 {
                breakdown
            } else if let line = row.sizeLines.first {
                numbers(files: line.filesText, added: line.addedText, removed: line.removedText) {
                    PullRequestKindIcon(icon: line.icon, name: line.name)
                }
            } else {
                numbers(files: row.size.filesText ?? "", added: row.size.addedText, removed: row.size.removedText) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .font(.system(size: 12).monospacedDigit())
        .lineLimit(1)
        .fixedSize()
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help)
    }

    /// One line: the icon, then the three numbers.
    private func numbers(files: String, added: String, removed: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 0) {
            icon().frame(width: Self.iconWidth, alignment: .leading)
            Text(files)
                .foregroundStyle(.secondary)
                .frame(minWidth: Self.filesWidth, alignment: .trailing)
            Text(added)
                .foregroundStyle(Style.countAdded)
                .frame(minWidth: Self.countWidth, alignment: .trailing)
            Text(removed)
                .foregroundStyle(Style.countRemoved)
                .frame(minWidth: Self.countWidth, alignment: .trailing)
        }
        .frame(height: PullRequestTableMetrics.stateLine)
    }

    /// A line per kind, the rule, and the sum. A grid, so a number wider than its slot widens
    /// that slot on every line and the columns still add down.
    private var breakdown: some View {
        Grid(alignment: .trailing, horizontalSpacing: 0, verticalSpacing: PullRequestTableMetrics.lineGap) {
            ForEach(row.sizeLines) { line in
                GridRow {
                    PullRequestKindIcon(icon: line.icon, name: line.name)
                        .frame(width: Self.iconWidth, alignment: .leading)
                        .gridColumnAlignment(.leading)
                    count(line.filesText, .secondary, width: Self.filesWidth)
                    count(line.addedText, Style.countAdded, width: Self.countWidth)
                    count(line.removedText, Style.countRemoved, width: Self.countWidth)
                }
                .frame(height: PullRequestTableMetrics.stateLine)
            }
            Rectangle()
                .fill(Style.hairline)
                .frame(height: PullRequestTableMetrics.sizeRule)
                .gridCellColumns(4)
            GridRow {
                Color.clear.frame(width: Self.iconWidth, height: 1)
                count(row.size.filesText ?? "", .secondary, width: Self.filesWidth)
                count(row.size.addedText, Style.countAdded, width: Self.countWidth)
                count(row.size.removedText, Style.countRemoved, width: Self.countWidth)
            }
            .frame(height: PullRequestTableMetrics.stateLine)
        }
    }

    private func count(_ text: String, _ style: some ShapeStyle, width: CGFloat) -> some View {
        Text(text)
            .foregroundStyle(style)
            .frame(minWidth: width, alignment: .trailing)
    }

    /// The total in words, then each kind's line, or why a breakdown that is on is not shown.
    private var help: String {
        var lines = [row.size.words + "."]
        if row.sizeLines.count > 1 {
            lines += row.sizeLines.map { $0.words + "." }
        } else if let line = row.sizeLines.first {
            lines.append("All of them are \(line.name).")
        }
        if let note = row.sizeNote { lines.append(note) }
        return lines.joined(separator: "\n")
    }
}

/// A kind of file's icon in a small rounded tile, as the owner's sketch draws it. A name that is
/// not an SF Symbol shows the kind's first letter instead, so a mistyped icon still says
/// something.
struct PullRequestKindIcon: View {
    let icon: String
    let name: String

    var body: some View {
        Group {
            if NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil {
                Image(systemName: icon)
                    .font(.system(size: 7.5, weight: .bold))
            } else {
                Text(verbatim: String(name.prefix(1)).uppercased())
                    .font(.system(size: 8.5, weight: .bold))
            }
        }
        .foregroundStyle(.secondary)
        .frame(width: 14, height: 13)
        .background(RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.07)))
        .accessibilityLabel(name)
    }
}

// MARK: - Opened

/// The author's face and login, and how long ago it was opened under them.
struct PullRequestTableOpenedCell: View {
    let row: PullRequestTableRow

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.underGap) {
            HStack(spacing: 6) {
                PullRequestFaceView(face: row.authorFace)
                Text(row.authorName.text)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(row.authorName.help ?? PullRequestTableDates.person(row.author))
            }
            .frame(height: Metrics.face)
            .listRowLink(row.addresses.author)
            Text(row.opened)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(height: Metrics.smallLine)
                .help("Opened " + PullRequestTableDates.text(row.openedAt))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Opened by \(row.authorName.accessibilityLabel), \(row.opened)")
    }
}

/// Dates as the cells' tooltips write them.
enum PullRequestTableDates {
    static func text(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    /// "Ada Park, @ada-park".
    static func person(_ person: Person) -> String {
        person.displayName == person.login ? person.handle : "\(person.displayName), \(person.handle)"
    }
}

// MARK: - Reviewers

/// A stack of faces with the count of people and teams under it. No marks on the faces and no
/// sentence: pointing at the stack shows everyone, each with their state in GitHub's words.
struct PullRequestTableReviewersCell: View {
    let row: PullRequestTableRow

    /// The most faces drawn. The count under them says how many there are in all.
    static let mostFaces = 5

    var body: some View {
        if row.reviewers.isEmpty {
            Text("None")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(height: Metrics.smallLine)
                .help("No one is asked to review, and no one has reviewed")
        } else {
            VStack(alignment: .leading, spacing: Metrics.underGap) {
                let shown = row.reviewers.prefix(Self.mostFaces)
                PullRequestFaceStack(faces: shown.map(\.face), addresses: shown.map(\.address))
                    .frame(height: Metrics.face)
                Text(row.reviewerCount ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(height: Metrics.smallLine)
            }
            .contentShape(Rectangle())
            .hoverReadout { PullRequestReviewersReadout(reviewers: row.reviewers) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Reviewers: " + row.reviewers.map { "\($0.name.accessibilityLabel), \($0.state.name)" }
                .joined(separator: "; "))
        }
    }
}

/// Everyone on the stack, each with their state in GitHub's own words.
struct PullRequestReviewersReadout: View {
    let reviewers: [PullRequestReviewer]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("REVIEWERS, FROM GITHUB")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(reviewers) { reviewer in
                    GridRow {
                        HStack(spacing: 6) {
                            PullRequestFaceView(face: reviewer.face, size: 16)
                            Text(reviewer.name.text)
                                .font(.system(size: 12))
                                .lineLimit(1)
                        }
                        PullRequestStateLabel(text: reviewer.state.name, tone: reviewer.state.tone, size: 12)
                    }
                }
            }
        }
        .fixedSize()
        .padding(12)
    }
}

// MARK: - The states

/// Status over merge.
struct PullRequestTableStatusCell: View {
    let row: PullRequestTableRow

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lineGap) {
            PullRequestStateLabel(text: row.states.statusText, tone: row.states.status.tone, size: 12, truncates: true)
                .frame(height: Metrics.stateLine)
            if let merge = row.states.merge {
                PullRequestStateLabel(text: merge.name, tone: merge.tone, size: 12, truncates: true)
                    .frame(height: Metrics.stateLine)
            }
        }
        .statesReadout(row)
    }
}

/// GitHub's review decision over the comment total. Review threads are not on the row.
struct PullRequestTableReviewCell: View {
    let row: PullRequestTableRow

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.underGap) {
            PullRequestStateLabel(text: row.states.review.name, tone: row.states.review.tone, size: 12, truncates: true)
                .frame(height: Metrics.stateLine)
                .statesReadout(row)
            if let comments = row.comments {
                Text(comments)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(height: Metrics.smallLine)
                    .help("Conversation comments, comments on lines, and reviews with a body")
                    .listRowLink(row.addresses.conversation)
            }
        }
    }
}

/// The checks, running, then failed, then passed, one count to a line, then the last push.
struct PullRequestTableChecksCell: View {
    let row: PullRequestTableRow

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.underGap) {
            VStack(alignment: .leading, spacing: Metrics.lineGap) {
                if row.states.checks.counts.isEmpty {
                    PullRequestStateLabel(text: PullRequestStates.Checks.Value.none.name, tone: .neutral, size: 12, truncates: true)
                        .frame(height: Metrics.stateLine)
                }
                ForEach(row.states.checks.counts) { count in
                    PullRequestStateLabel(text: count.text, tone: count.value.tone, size: 12, truncates: true)
                        .frame(height: Metrics.stateLine)
                }
            }
            .listRowLink(row.addresses.checks)
            .statesReadout(row)
            if let lastPush = row.lastPush, let date = row.lastPushAt {
                Text(lastPush)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(height: Metrics.smallLine)
                    .help("Last pushed " + PullRequestTableDates.text(date))
            }
        }
    }
}

extension View {
    /// The states' hover readout: each state named, with what it means, how long it has had its
    /// status, and the checks skipped or cancelled.
    fileprivate func statesReadout(_ row: PullRequestTableRow) -> some View {
        contentShape(Rectangle())
            .hoverReadout {
                PullRequestStatesReadout(states: row.states, time: "For \(row.timeText), \(row.timeInStatus.basis)",
                                         baseBranch: row.baseBranch)
            }
    }
}

// MARK: - A group's heading

/// A group's heading in a grouped list: a disclosure triangle, the group's name and how many
/// pull requests it holds. A click anywhere on it opens or closes the group (`PullRequestTable`).
struct PullRequestTableHeading: View {
    let heading: PullRequestTableItem.Heading

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(heading.isOpen ? 90 : 0))
                .frame(width: 10)
            Text(heading.title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(heading.count)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(.leading, 9)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heading.accessibilityLabel)
        .accessibilityValue(heading.isOpen ? "Open" : "Closed")
        .accessibilityAddTraits(.isButton)
    }
}
