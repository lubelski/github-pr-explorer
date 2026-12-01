import AppKit
import PRInspectorCore
import SwiftUI

/// Settings, Debugging, Sync: read-only facts for finding out why something went wrong. It
/// shows counts, paths and problems, never pull request content. It was all of Debugging until
/// Debugging had sections of its own (Figma F.10): Sync, this, then History and Rate Limits.
struct DebuggingSettingsView: View {
    let configuration: ConfigurationModel
    let context: SettingsContext
    @State private var copied = false

    var body: some View {
        let report = DiagnosticsReport(configuration: configuration, context: context)
        Form {
            Section {
                HStack {
                    Text("For finding out why something went wrong. Copy Diagnostics puts all of this on the clipboard as plain text, with the rate limits.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(copied ? "Copied" : "Copy Diagnostics") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report.plainText, forType: .string)
                        copied = true
                    }
                }
            }
            ForEach(report.groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.rows, id: \.label) { row in
                        LabeledContent(row.label) {
                            Text(row.value)
                                .textSelection(.enabled)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
            Section("Problems since launch") {
                if configuration.problemLog.isEmpty {
                    Text("None.").foregroundStyle(.secondary)
                } else {
                    ForEach(configuration.problemLog.reversed()) { problem in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(problem.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            Text(problem.date.formatted(date: .abbreviated, time: .standard))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// What Debugging shows, as groups of rows and as plain text for Copy Diagnostics.
@MainActor
struct DiagnosticsReport {
    struct Row { var label: String; var value: String }
    struct Group { var title: String; var rows: [Row] }

    var groups: [Group]
    /// Groups Copy Diagnostics adds after `groups`, which Debugging shows in a section of its
    /// own: the rate limits.
    var copiedAfter: [Group]
    var problems: [ConfigurationModel.LoggedProblem]

    init(configuration: ConfigurationModel, context: SettingsContext) {
        let build = context.build
        let world = context.world
        let snapshot = configuration.snapshot
        func count(_ state: PullRequestState) -> Int { world.pullRequests.count { $0.state == state } }
        let history: String = if let problem = configuration.historyProblem {
            "Not working: \(problem)"
        } else {
            "Working, \(configuration.versions.count) \(configuration.versions.count == 1 ? "version" : "versions")"
        }
        groups = [
            Group(title: "Build", rows: [
                Row(label: "Version", value: build.version),
                Row(label: "Build", value: build.build),
                Row(label: "Commit", value: build.commit),
            ]),
            Group(title: "Mock world", rows: [
                Row(label: "Pull requests", value: "\(world.pullRequests.count): \(count(.open)) open, \(count(.merged)) merged, \(count(.closed)) closed"),
                Row(label: "Repositories", value: "\(world.repositories.count)"),
                Row(label: "People", value: "\(world.people.count)"),
                Row(label: "Teams", value: "\(world.teams.count)"),
                Row(label: "Seen from", value: world.now.formatted(.iso8601)),
            ]),
            Self.syncGroup(context.sync),
            Group(title: "Configuration", rows: [
                Row(label: "Folder", value: configuration.displayPath),
                Row(label: "Watching for changes", value: configuration.isWatching ? "Yes" : "No"),
                Row(label: "History", value: history),
                Row(label: "Files with problems", value: snapshot.problems.isEmpty ? "None" : snapshot.problems.map(\.file).joined(separator: ", ")),
            ]),
        ]
        copiedAfter = [Self.rateLimitGroup(context.sync)]
        problems = configuration.problemLog
    }

    /// Counts and times only, never pull request content or the token.
    static func syncGroup(_ sync: SyncModel) -> Group {
        let status = sync.status
        let now = sync.now
        var rows = [
            Row(label: "Source", value: sync.source.title),
            Row(label: "gh", value: sync.ghPath ?? "Not found"),
            Row(label: "Account", value: status?.accountLogin ?? (status?.hasLogin == false ? "No gh login" : "Not checked yet")),
        ]
        if let status {
            let run = status.lastRun
            rows += [
                Row(label: "Pull requests", value: "\(status.pullRequestCount), \(status.detailedCount) with full detail"),
                Row(label: "Last sync", value: status.lastSuccessAt.map { "\($0.formatted(.iso8601)), \(RelativeAge.ago($0, now: now))" } ?? "Never"),
                Row(label: "Last run", value: "\(run.totalRequests) requests, GraphQL \(run.graphQLPoints) points, REST \(run.restPoints) (\(run.restNotModified) not modified), \(String(format: "%.1f", status.lastRunSeconds ?? 0)) s"),
                Row(label: "Since launch", value: "\(status.session.totalRequests) requests, GraphQL \(status.session.graphQLPoints) points, REST \(status.session.restPoints)"),
                Row(label: "Problem", value: status.problem.map { $0.shortText(now: now) } ?? "None"),
            ]
        }
        rows.append(Row(label: "Index", value: (sync.indexLocation.path as NSString).abbreviatingWithTildeInPath))
        return Group(title: "Sync", rows: rows)
    }

    /// The last reading of each of GitHub's rate limits, as Rate Limits shows them.
    static func rateLimitGroup(_ sync: SyncModel) -> Group {
        let rows = RateLimitsSettingsView.resources.compactMap { key, label in
            sync.status?.rateLimits[key].map { Row(label: label, value: RateLimitsSettingsView.line($0, now: sync.now)) }
        }
        return Group(title: "Rate limits", rows: rows.isEmpty ? [Row(label: "Readings", value: "None yet")] : rows)
    }

    var plainText: String {
        var text = "PR Inspector diagnostics\n"
        for group in groups + copiedAfter {
            text += "\n\(group.title)\n"
            for row in group.rows { text += "  \(row.label): \(row.value)\n" }
        }
        text += "\nProblems since launch\n"
        if problems.isEmpty { text += "  None\n" }
        for problem in problems { text += "  \(problem.date.formatted(.iso8601)) \(problem.text)\n" }
        return text
    }
}

/// Settings, Debugging, Rate Limits: how much of each of GitHub's hourly rate limits is left, as
/// the sync last read it from GitHub's answers (Figma F.10 B). It reads the sync's status, never
/// the network. Each bar fills as its limit is used.
struct RateLimitsSettingsView: View {
    let sync: SyncModel

    /// GitHub's names for the limits the sync spends, and the names shown for them.
    static let resources = [("graphql", "GraphQL"), ("core", "REST")]

    var body: some View {
        let readings = Self.resources.compactMap { key, label in sync.status?.rateLimits[key].map { (label, $0) } }
        Form {
            Section {
                Text("The sync keeps to half of each of GitHub's hourly rate limits, so your other tools have the rest. GitHub says how much is left in each answer, and this is the last it said.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if readings.isEmpty {
                Section {
                    Text(sync.source == .mock
                         ? "No readings. Pull requests come from the mock data, so the sync has not asked GitHub for anything."
                         : "No readings yet. The sync reads them with its first request to GitHub.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Section {
                    ForEach(readings, id: \.0) { label, reading in
                        RateLimitRow(title: label, reading: reading, now: sync.now)
                    }
                }
            }
            if let status = sync.status, sync.source == .github {
                Section("Requests") {
                    LabeledContent("Last run", value: "\(status.lastRun.totalRequests) requests: GraphQL \(status.lastRun.graphQLPoints) points, REST \(status.lastRun.restPoints)")
                    LabeledContent("Since launch", value: "\(status.session.totalRequests) requests: GraphQL \(status.session.graphQLPoints) points, REST \(status.session.restPoints)")
                }
            }
            Section {
                FileFootnote(text: "pr-inspector-ctl sync status shows these too.")
            }
        }
        .formStyle(.grouped)
    }

    /// "4,870 of 5,000 left · resets in 38 min".
    static func line(_ reading: RateLimitReading, now: Date) -> String {
        let seconds = reading.resetAt.timeIntervalSince(now)
        let reset = seconds <= 0 ? "reset since" : "resets in \(RelativeAge.short(seconds))"
        return "\(reading.summary) · \(reset)"
    }
}

/// One rate limit: its name, what is left and when it resets, and a bar that fills as it is used.
struct RateLimitRow: View {
    let title: String
    let reading: RateLimitReading
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).fontWeight(.medium)
                Spacer()
                Text(RateLimitsSettingsView.line(reading, now: now))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: Double(max(0, reading.limit - reading.remaining)), total: Double(max(1, reading.limit)))
                .progressViewStyle(.linear)
                .accessibilityLabel("\(title) rate limit used")
        }
        .padding(.vertical, 2)
    }
}
