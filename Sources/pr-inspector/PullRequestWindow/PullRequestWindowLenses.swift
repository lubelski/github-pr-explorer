import PRInspectorCore
import SwiftUI

// The pull request window's bar of lenses and the lenses other than Changes
// (`PullRequestWindowChangesLens`). Each lens shows what the index already holds.

// MARK: - The bar

/// The bar of lenses along the top of the window (Figma row F.14): each lens's name with its
/// count drawn light, the chosen one marked under it, as the browser's developer tools draw their
/// panels, the owner's model for the app. Command-1 to Command-5 choose them in order. At its end,
/// the chosen lens's own controls.
struct PullRequestWindowLensBar<Controls: View>: View {
    let pullRequest: PullRequest
    let lens: PullRequestWindowLens
    let choose: (PullRequestWindowLens) -> Void
    @ViewBuilder let controls: () -> Controls

    static var height: CGFloat { 34 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(PullRequestWindowLens.allCases.enumerated()), id: \.element) { position, each in
                tab(each, key: position + 1)
            }
            Spacer(minLength: 12)
            controls()
        }
        .layoutProbe("window.lens-bar")
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .frame(height: Self.height)
        .background(Style.surface)
    }

    private func tab(_ each: PullRequestWindowLens, key: Int) -> some View {
        let isChosen = each == lens
        return Button { choose(each) } label: {
            HStack(spacing: 5) {
                Text(each.title)
                    .font(.system(size: 12.5, weight: isChosen ? .semibold : .regular))
                    .foregroundStyle(isChosen ? .primary : .secondary)
                if let count = each.count(for: pullRequest) {
                    Text(verbatim: "\(count)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 9)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if isChosen {
                    Rectangle().fill(Color.primary.opacity(0.8)).frame(height: 2).padding(.horizontal, 6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character(String(key))), modifiers: .command)
        .help("\(each.meaning) (\u{2318}\(key))")
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }
}

/// A lens's first line: what it holds, and where GitHub shows the same.
struct PullRequestWindowLensHeading: View {
    let text: String
    var address: URL?

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 12.5, weight: .semibold))
            Spacer(minLength: 8)
            if let address {
                GitHubLink(address: address) {
                    HStack(spacing: 3) {
                        Text("Open on GitHub")
                        Image(systemName: "arrow.up.right").imageScale(.small)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
            }
        }
        .frame(height: 24)
    }
}

/// What a lens says when the index holds nothing for it.
struct PullRequestWindowLensNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
    }
}

/// The column a lens's text is set in: never wider than reads well, at the window's leading side.
private extension View {
    func lensColumn(maxWidth: CGFloat = 860) -> some View {
        self
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Description

/// The Description lens: the description with the room to read it, and the labels, linked
/// issues, milestone and assignees the author set beside it.
struct PullRequestWindowDescriptionLens: View {
    let model: AppModel
    let pullRequest: PullRequest

    var body: some View {
        ScrollView(.vertical) {
            PullRequestWindowDescriptionContent(model: model, pullRequest: pullRequest)
                .padding(.top, 6)
                .lensColumn(maxWidth: 720)
        }
    }
}

// MARK: - Checks

/// The Checks lens: every check on the latest commit under a heading for its state, running
/// first, then failed, then passed, then cancelled and skipped. Each with whether it is
/// required, what went wrong, and how long it ran.
///
/// The index holds a check's name, state, whether it is required, its times and a one-line
/// summary of a failure. It does not hold the check's own page or log, the workflow or app it
/// belongs to, its output beyond that line, or the checks of earlier commits, so a check opens
/// the pull request's checks on GitHub rather than its own.
struct PullRequestWindowChecksLens: View {
    let pullRequest: PullRequest
    let now: Date

    var body: some View {
        let checks = PullRequestWindowChecks.ordered(pullRequest.checks)
        let addresses = PullRequestAddresses(pullRequest)
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                PullRequestWindowLensHeading(text: heading, address: addresses.checks)
                if !pullRequest.provenance.checks.isFetched {
                    PullRequestWindowLensNote(text: "The checks are not fetched yet.")
                } else if checks.isEmpty {
                    PullRequestWindowLensNote(text: "No check has run on the latest commit.")
                }
                // One view per state, so the lazy stack never sees two rows with the same identity:
                // names can repeat, and positions repeat from one state to the next.
                ForEach(PullRequestWindowChecks.order.filter { state in checks.contains { $0.state == state } }, id: \.self) { state in
                    let ofState = checks.filter { $0.state == state }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(PullRequestWindowChecks.name(of: state).uppercased()) \u{00B7} \(ofState.count)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .kerning(0.3)
                            .foregroundStyle(.secondary)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                        ForEach(Array(ofState.enumerated()), id: \.offset) { _, check in
                            PullRequestWindowCheckRow(check: check, now: now, address: addresses.checks)
                        }
                    }
                }
            }
            .lensColumn()
        }
    }

    private var heading: String {
        let count = pullRequest.checks.count
        return count == 1 ? "1 check on the latest commit" : "\(count) checks on the latest commit"
    }
}

/// One check: its state's symbol, its name, "required", what went wrong, and how long it ran.
struct PullRequestWindowCheckRow: View {
    let check: Check
    let now: Date
    let address: URL

    var body: some View {
        let tone = PullRequestWindowChecks.tone(of: check.state)
        HStack(spacing: 8) {
            Text(verbatim: tone.symbol)
                .font(.system(size: 9))
                .foregroundStyle(tone.color)
                .accessibilityHidden(true)
            GitHubLink(address: address) {
                Text(check.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            .help("\(check.name): \(PullRequestWindowChecks.name(of: check.state).lowercased()). Open the checks on GitHub")
            if check.isRequired {
                Tag(text: "required")
            }
            if let summary = check.failureSummary {
                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(summary)
            }
            Spacer(minLength: 8)
            if let time = PullRequestWindowChecks.timeText(check, now: now) {
                Text(time)
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .frame(height: 26)
        .overlay(alignment: .bottom) { Rectangle().fill(Style.hairline.opacity(0.5)).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Conversation

/// The Conversation lens: comments, reviews, threads on lines and what happened, oldest first.
///
/// The index holds each comment's author, time and markdown, each review's state and body, each
/// thread's file, line, quoted line and comments, and a line for each event. It does not hold
/// reactions, edits, comments hidden as off-topic, which review a thread's comment was part of,
/// or a comment's own address on GitHub, so nothing here opens one comment.
struct PullRequestWindowConversationLens: View {
    let model: AppModel
    let pullRequest: PullRequest

    var body: some View {
        let items = pullRequest.conversation
        let addresses = PullRequestAddresses(pullRequest)
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 10) {
                PullRequestWindowLensHeading(text: heading, address: addresses.conversation)
                if !pullRequest.provenance.timeline.isFetched {
                    PullRequestWindowLensNote(text: "The conversation is not fetched yet.")
                } else if items.isEmpty {
                    PullRequestWindowLensNote(text: "Nothing has been said or done on this pull request yet.")
                }
                ForEach(items) { item in
                    PullRequestWindowConversationEntry(item: item, model: model)
                }
            }
            .lensColumn(maxWidth: 760)
        }
    }

    private var heading: String {
        var parts: [String] = []
        if let total = pullRequest.commentTotal { parts.append(total == 1 ? "1 comment" : "\(total) comments") }
        let threads = pullRequest.reviewThreads.count
        if threads > 0 {
            let open = pullRequest.unresolvedThreads.count
            parts.append(threads == 1 ? "1 thread on a line, \(open) open" : "\(threads) threads on lines, \(open) open")
        }
        let reviews = pullRequest.reviews.count
        if reviews > 0 { parts.append(reviews == 1 ? "1 review" : "\(reviews) reviews") }
        return parts.isEmpty ? "Conversation" : parts.joined(separator: " \u{00B7} ")
    }
}

/// One entry of the conversation.
struct PullRequestWindowConversationEntry: View {
    let item: PullRequestConversationItem
    let model: AppModel

    var body: some View {
        switch item {
        case .comment(let comment):
            card {
                byline(comment.author, verb: "commented", tone: nil, at: comment.createdAt)
                markdown(comment.body)
            }
        case .review(let review):
            card {
                byline(review.reviewer, verb: PullRequestConversationItem.verb(of: review.state),
                       tone: PullRequestConversationItem.tone(of: review.state), at: review.submittedAt)
                if !review.body.isEmpty { markdown(review.body) }
            }
        case .thread(let thread):
            card {
                HStack(spacing: 6) {
                    Text(verbatim: "\(thread.path):\(thread.line)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                    if thread.isResolved { Tag(text: "resolved") }
                    if thread.isOutdated { Tag(text: "outdated") }
                }
                Text(thread.quotedLine)
                    .font(.system(size: 11.5, design: .monospaced))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05)))
                ForEach(thread.comments) { comment in
                    byline(comment.author, verb: nil, tone: nil, at: comment.createdAt)
                        .padding(.top, 2)
                    markdown(comment.body)
                }
            }
        case .event(let event):
            HStack(spacing: 6) {
                Text(verbatim: "\u{25CB}")
                    .font(.system(size: 7))
                    .foregroundStyle(.tertiary)
                Text(event.summary)
                    .lineLimit(2)
                Text(PullRequestAge.ago(event.occurredAt, now: model.now))
                    .foregroundStyle(.tertiary)
                    .help(PullRequestTableDates.text(event.occurredAt))
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .padding(.leading, 10)
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Style.cornerRadius).strokeBorder(Style.hairline, lineWidth: 1))
    }

    /// The face, the name, what they did, and when.
    private func byline(_ person: Person, verb: String?, tone: PullRequestStateTone?, at date: Date) -> some View {
        HStack(spacing: 6) {
            GitHubLink(address: GitHubAddress.person(person)) {
                HStack(spacing: 6) {
                    PullRequestFaceView(face: PullRequestFace(person: person), size: 16)
                    Text(model.shorthands.name(forLogin: person.login).text)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .help(PullRequestTableDates.person(person))
            if person.isBot { Tag(text: "bot") }
            if let verb {
                if let tone {
                    PullRequestStateLabel(text: verb, tone: tone, size: 12)
                } else {
                    Text(verb).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Text(PullRequestAge.ago(date, now: model.now))
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .help(PullRequestTableDates.text(date))
        }
    }

    @ViewBuilder
    private func markdown(_ text: String) -> some View {
        let blocks = MarkdownBlock.parse(text)
        if !blocks.isEmpty {
            MarkdownTextView(document: MarkdownDocument(blocks: blocks))
                .font(Style.body)
        }
    }
}

// MARK: - Commits

/// The Commits lens: every commit on the branch, oldest first, as GitHub lists them: its short
/// hash, which opens it on GitHub with its changes, its subject and the rest of its message,
/// who wrote it and when.
///
/// The index holds each commit's hash, message, author and time. It does not hold a commit's own
/// changes, its checks, who committed it as against who wrote it, whether it is signed, or its
/// parents, so a merge commit looks like any other.
struct PullRequestWindowCommitsLens: View {
    let model: AppModel
    let pullRequest: PullRequest

    var body: some View {
        let addresses = PullRequestAddresses(pullRequest)
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                PullRequestWindowLensHeading(text: heading, address: addresses.commits)
                if !pullRequest.provenance.files.isFetched {
                    PullRequestWindowLensNote(text: "The commits are not fetched yet.")
                }
                ForEach(pullRequest.commits) { commit in
                    PullRequestWindowCommitRow(commit: commit, address: addresses.commit(commit.id), model: model)
                }
            }
            .lensColumn()
        }
    }

    private var heading: String {
        var text = pullRequest.commits.count == 1 ? "1 commit" : "\(pullRequest.commits.count) commits"
        if let pushed = pullRequest.lastPushAt { text += ", last pushed " + PullRequestAge.ago(pushed, now: model.now) }
        return text
    }
}

/// One commit: its short hash, its subject over the rest of its message, its author and when.
struct PullRequestWindowCommitRow: View {
    let commit: Commit
    let address: URL
    let model: AppModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            GitHubLink(address: address) {
                Text(commit.shortID)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .help("Open this commit and its changes on GitHub")
            VStack(alignment: .leading, spacing: 3) {
                Text(commit.subject)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
                    .textSelection(.enabled)
                if !commit.messageBody.isEmpty {
                    Text(commit.messageBody)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(6)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GitHubLink(address: GitHubAddress.person(commit.author)) {
                HStack(spacing: 5) {
                    PullRequestFaceView(face: PullRequestFace(person: commit.author), size: 15)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                    Text(model.shorthands.name(forLogin: commit.author.login).text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .help(PullRequestTableDates.person(commit.author))
            Text(PullRequestAge.ago(commit.authoredAt, now: model.now))
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .frame(minWidth: 56, alignment: .trailing)
                .help(PullRequestTableDates.text(commit.authoredAt))
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(Style.hairline.opacity(0.5)).frame(height: 1) }
    }
}
