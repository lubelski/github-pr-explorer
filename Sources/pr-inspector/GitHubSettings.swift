import PRInspectorCore
import SwiftUI

/// Settings, GitHub: where pull requests come from, the gh login, and how often to sync.
/// Everything here is in `settings.json`, except what the sync reports, which it reads from the
/// sync and never from the network itself. The repositories watched in full are in Settings,
/// Repositories, and the rate limits in Debugging, Rate Limits, since 2026-11-30 (Figma F.10).
struct GitHubSettingsView: View {
    let configuration: ConfigurationModel
    let sync: SyncModel
    @Environment(\.isRenderingPreview) private var rendering

    static let intervals = [60, 120, 300, 600, 900, 1800, 3600]

    var body: some View {
        let settings = configuration.snapshot.settings
        Form {
            Section {
                Picker(selection: Binding(get: { settings.pullRequestSource }, set: { configuration.setPullRequestSource($0) })) {
                    ForEach(PullRequestSource.allCases, id: \.self) { source in
                        Text(source.title).tag(source)
                    }
                } label: {
                    Text("Pull requests from")
                    Text(settings.pullRequestSource == .mock
                         ? "The built-in placeholder pull requests, with no network and no sign-in."
                         : "Open pull requests on GitHub that involve you, read through the gh login. Read-only: nothing is sent back.")
                }
                .pickerStyle(.segmented)
            }

            Section("Login") {
                LabeledContent {
                    Text(sync.ghPath ?? "Not found")
                        .foregroundStyle(sync.ghPath == nil ? .orange : .secondary)
                        .textSelection(.enabled)
                } label: {
                    Text("GitHub command line tool")
                    if sync.ghPath == nil {
                        Text("Install it with `brew install gh`, then run `gh auth login` in Terminal.")
                    }
                }
                LabeledContent {
                    HStack(spacing: 10) {
                        Text(accountText)
                            .foregroundStyle(sync.status?.hasLogin == false ? .orange : .primary)
                        Button("Check Again") { sync.checkAgain() }
                            .disabled(rendering || sync.status?.isSyncing == true)
                    }
                } label: {
                    Text("Account")
                    Text("The token comes from `gh auth token` each time it is needed. It is never stored.")
                }
            }

            Section {
                Picker(selection: Binding(get: { settings.syncIntervalSeconds }, set: { configuration.setSyncInterval($0) })) {
                    ForEach(intervals(including: settings.syncIntervalSeconds), id: \.self) { seconds in
                        Text(Self.intervalName(seconds)).tag(seconds)
                    }
                } label: {
                    Text("Check for changes every")
                    Text("A light check of the list. A pull request that changed, or that you open, then has its detail fetched.")
                }
                if let status = sync.status, settings.pullRequestSource == .github {
                    LabeledContent("Last sync", value: status.lastSuccessAt.map { RelativeAge.ago($0, now: sync.now) } ?? "Never")
                    LabeledContent("Pull requests", value: "\(status.pullRequestCount), \(status.detailedCount) with full detail")
                    if let problem = status.problem {
                        LabeledContent("Problem") {
                            Text(problem.explanation)
                                .foregroundStyle(.orange)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } header: {
                Text("Sync")
            } footer: {
                FileFootnote(text: "The sync keeps to half of GitHub's hourly rate limits, so your other tools have the rest. Debugging, Rate Limits shows how much is left.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }

            Section {
                FileFootnote(text: "Saved in settings.json as pullRequestSource and syncIntervalSeconds. pr-inspector-ctl config set changes them too, and pr-inspector-ctl sync status reports the sync. Besides the pull requests that involve you, every open one in the repositories watched in Settings, Repositories is fetched. Synced data is a cache in \(displayIndexFolder), never in the configuration folder.")
            }
            if let problem = configuration.snapshot.problems.first(where: { $0.file == ConfigurationSettings.fileName }) {
                Section {
                    ProblemRow(problem: problem, configuration: configuration)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            // Once per launch, ask the sync whose login it is, so this section can say before
            // the switch is turned on. It is a request to the sync, which does the work.
            if !rendering, sync.status == nil { sync.checkAgain() }
        }
    }

    private var accountText: String {
        guard let status = sync.status else { return "Not checked yet" }
        if status.hasLogin == false {
            return status.problem.map { $0 == .ghMissing ? "No gh login" : $0.shortText(now: sync.now) } ?? "No gh login"
        }
        if status.isSyncing, status.accountLogin == nil { return "Checking…" }
        return status.accountLogin.map { "Signed in as \($0)" } ?? (status.problem?.shortText(now: sync.now) ?? "Not checked yet")
    }

    private var displayIndexFolder: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = sync.indexLocation.deletingLastPathComponent().path
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    private func intervals(including current: Int) -> [Int] {
        Self.intervals.contains(current) ? Self.intervals : (Self.intervals + [current]).sorted()
    }

    static func intervalName(_ seconds: Int) -> String {
        if seconds % 3600 == 0 { return seconds == 3600 ? "1 hour" : "\(seconds / 3600) hours" }
        if seconds % 60 == 0 { return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes" }
        return "\(seconds) seconds"
    }
}
