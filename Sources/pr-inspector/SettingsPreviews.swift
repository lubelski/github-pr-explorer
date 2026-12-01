import AppKit
import PRInspectorCore
import SwiftUI

/// Settings' render states, for `--render-previews`: the Settings window on each section, and a
/// repository's page. Each fills a temporary configuration folder of its own, made for the render
/// and removed afterwards. A render never reads or writes the real folder under ~/Library, nor
/// the preferences.
///
/// Versions are dated a fixed time before the mock world's `now`, and History measures from
/// that moment, so the images read the same on every run.
@MainActor
enum SettingsPreviews {
    struct State {
        let name: String
        var size = SettingsWindowView.size
        /// Lays the window out as the app's window does on its first showing: the content is
        /// not pinned to the image's size, and once it is laid out, its least size is measured,
        /// as a window that keeps its content's minimum size measures it. Without this the
        /// renders never measure at another width (`MarkdownTextView`).
        var measuresLeastSize = false
        let view: () -> AnyView
    }

    /// Folders made by this run, removed once every image is drawn.
    private(set) static var folders: [URL] = []

    static func removeFolders() {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders = []
    }

    /// A store in a new temporary folder, with each version a few minutes after the last.
    static func store(gitPath: String = ConfigurationHistory.defaultGitPath) -> ConfigurationStore {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "pr-inspector-render-\(UUID().uuidString)", directoryHint: .isDirectory)
        folders.append(folder)
        var date = MockWorld.now.addingTimeInterval(-26 * 3600)
        let steps: [TimeInterval] = [0, 3 * 3600, 7 * 3600, 40 * 60, 9 * 60, 4 * 3600, 2 * 3600, 25 * 60]
        var step = 0
        return ConfigurationStore(folder: folder, gitPath: gitPath, commitDate: {
            date = date.addingTimeInterval(steps[min(step, steps.count - 1)])
            step += 1
            return date
        })
    }

    static func write(_ text: String, _ file: String, in store: ConfigurationStore) {
        let url = store.url(for: file)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url, options: .atomic)
    }

    /// A configuration a team has been using for a day: a few changes from Settings, one by
    /// hand and one from ctl.
    static func usedStore() -> ConfigurationStore {
        let store = store()
        _ = try? store.prepare(author: .app)
        _ = try? store.setShorthand(.repository, for: "acme/web", to: "Web", author: .settingsWindow)
        write(#"{"formatVersion": 1, "shorthands": [{"kind": "person", "for": "ada-park", "shorthand": "Ada"}]}"#,
              "shorthands.json", in: store)
        store.reload(committingAs: .editedOnDisk)
        _ = try? store.set(key: "syncIntervalSeconds", value: "600", author: .commandLine)
        _ = try? store.set(key: "appearance", value: "dark", author: .settingsWindow)
        return store
    }

    /// Placeholder shorthands for the mock world's repositories and people.
    static let sampleShorthands: [(ShorthandKind, String, String)] = [
        (.repository, "acme/api", "API"), (.repository, "acme/web", "Web"), (.repository, "acme/infra", "Infra"),
        (.person, "sam-rivera", "Sam"), (.person, "ada-park", "Ada"), (.person, "jo-lindqvist", "Jo"),
        (.person, "max-chen", "Max"), (.person, "deploy-preview-bot", "Previews"),
    ]

    /// A store with the sample shorthands, and with `extra` after them.
    static func shorthandStore(_ extra: [(ShorthandKind, String, String)] = []) -> ConfigurationStore {
        let store = store()
        for (kind, target, shorthand) in sampleShorthands + extra {
            _ = try? store.setShorthand(kind, for: target, to: shorthand, author: .settingsWindow)
        }
        return store
    }

    static func model(_ store: ConfigurationStore, configure: (ConfigurationModel) -> Void = { _ in }) -> ConfigurationModel {
        let model = ConfigurationModel(store: store, clock: { MockWorld.now.addingTimeInterval(-12 * 60) })
        model.start(watching: false)
        model.displayPath = "~/Library/Application Support/pr-inspector/config"
        configure(model)
        return model
    }

    /// A sync for renders: a fixed status, never a sync, never the network.
    static func previewSync(_ status: GitHubSyncStatus? = nil, ghPath: String? = "/opt/homebrew/bin/gh",
                            source: PullRequestSource = .mock) -> SyncModel {
        SyncModel(previewStatus: status, ghPath: ghPath, source: source, now: MockWorld.now)
    }

    /// The Settings window on `section`, over the configuration `model` holds, with the page of
    /// `repository` open over Repositories when one is given.
    static func window(_ model: ConfigurationModel, _ section: SettingsSection, sync: SyncModel = previewSync(),
                       commandLineTool: CommandLineTool? = nil, repository: String? = nil) -> AnyView {
        let world = MockWorld.standard
        let app = AppModel(index: world.index, now: world.now, build: .preview)
        app.apply(model.snapshot, previous: nil)
        let context = SettingsContext(build: .preview, world: world, updater: .unavailable(), sync: sync,
                                      index: { [app] in app.index }, commandLineTool: commandLineTool)
        let navigation = SettingsNavigation(section: section)
        if let repository { navigation.openRepository(repository) }
        return AnyView(SettingsWindowView(navigation: navigation, settings: SettingsWindowContext(configuration: model, context: context))
            .environment(\.historyNow, MockWorld.now)
            // Nothing opens from a render.
            .environment(\.gitHubOpener, GitHubOpener { _ in }))
    }

    /// Each section's state, in the window at the size it opens at, or taller, to show the whole
    /// of a tall section.
    static func states() -> [State] { sectionStates() }

    private static func sectionStates() -> [State] {
        [
            State(name: "settings-general") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .general)
            },
            State(name: "settings-general-broken-settings") {
                let store = usedStore()
                write(#"{"formatVersion": 1, "appearance": "dark", "syncIntervalSecond": 600}"#, "settings.json", in: store)
                return window(model(store), .general)
            },
            // The GitHub section (MAC-59), with a made-up sync status and placeholder names.
            State(name: "settings-github-mock") {
                let store = store()
                _ = try? store.prepare(author: .app)
                var status = GitHubSyncStatus()
                status.hasLogin = true
                status.accountLogin = "robin-quill"
                return window(model(store), .github, sync: previewSync(status))
            },
            State(name: "settings-github-on", size: CGSize(width: 900, height: 760)) {
                let store = store()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                return window(model(store), .github, sync: previewSync(Self.syncedStatus, source: .github))
            },
            State(name: "settings-github-gh-missing", size: CGSize(width: 900, height: 760)) {
                let store = store()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                var status = GitHubSyncStatus()
                status.hasLogin = false
                status.problem = .ghMissing
                return window(model(store), .github, sync: previewSync(status, ghPath: nil, source: .github))
            },
            State(name: "settings-github-rate-limited", size: CGSize(width: 900, height: 760)) {
                let store = store()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                var status = Self.syncedStatus
                status.problem = .rateLimited(until: MockWorld.now.addingTimeInterval(38 * 60))
                return window(model(store), .github, sync: previewSync(status, source: .github))
            },
            // Repositories (MAC-187, F.10 A): none, some watched and some not with the mock data,
            // the same synced from GitHub, and one repository's page (F.15 A).
            State(name: "settings-repositories-empty") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .repositories)
            },
            State(name: "settings-repositories") {
                window(model(repositoryStore()), .repositories)
            },
            State(name: "settings-repositories-github") {
                let store = repositoryStore()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                return window(model(store), .repositories, sync: previewSync(Self.syncedStatus, source: .github))
            },
            State(name: "settings-repository-page") {
                window(model(repositoryStore()), .repositories, repository: "acme/web")
            },
            State(name: "settings-repository-page-not-watched") {
                window(model(repositoryStore()), .repositories, repository: "acme/docs")
            },
            // Size Breakdowns (MAC-184): as shipped, and with a breakdown chosen for every
            // repository, one of a repository's own, and a breakdown made in the file.
            State(name: "settings-size-breakdowns", size: CGSize(width: 900, height: 1180)) {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .sizeBreakdowns)
            },
            State(name: "settings-size-breakdowns-chosen", size: CGSize(width: 900, height: 1440)) {
                window(model(sizeBreakdownStore()), .sizeBreakdowns)
            },
            // Shorthands (MAC-73): none, several, and two things that share one.
            State(name: "settings-shorthands-empty") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .shorthands)
            },
            State(name: "settings-shorthands", size: CGSize(width: 900, height: 860)) {
                window(model(shorthandStore()), .shorthands)
            },
            State(name: "settings-shorthands-clash", size: CGSize(width: 900, height: 860)) {
                window(model(shorthandStore([(.repository, "acme/docs", "Web")])), .shorthands)
            },
            // Command Line Tool: in an installed copy, at a placeholder path, and run without a bundle.
            State(name: "settings-command-line-tool") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .commandLineTool, commandLineTool: placeholderTool)
            },
            State(name: "settings-command-line-tool-unavailable") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .commandLineTool)
            },
            State(name: "settings-experiments") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .experiments)
            },
            // Debugging's sections (F.10 B). Sync is what Debugging showed before it had sections,
            // taller than the window to show the whole of it.
            State(name: "settings-debugging-sync", size: CGSize(width: 900, height: 1200)) {
                window(model(usedStore()), .sync)
            },
            State(name: "settings-debugging-sync-problems", size: CGSize(width: 900, height: 1420)) {
                let store = usedStore()
                let model = model(store)
                write(#"{"formatVersion": 1, "shorthands": [{"kind": "label", "for": "bug", "shorthand": "Bug"}]}"#,
                      "shorthands.json", in: store)
                model.reloadFromDisk()
                return window(model, .sync)
            },
            State(name: "settings-debugging-history") {
                let store = usedStore()
                let versions = (try? store.versions()) ?? []
                // Bring back settings.json as it was before the sync interval changed, as a version.
                if versions.count > 3 { _ = try? store.restore(versions[3].id, file: "settings.json", author: .settingsWindow) }
                return window(model(store) { model in
                    model.selectedVersionID = model.versions.first { $0.summary.hasPrefix("Changed") || $0.summary.hasPrefix("Added") }?.id
                }, .history)
            },
            State(name: "settings-debugging-history-latest") {
                window(model(usedStore()), .history)
            },
            State(name: "settings-debugging-history-unavailable") {
                let store = store(gitPath: "/nonexistent/git")
                return window(model(store), .history)
            },
            State(name: "settings-debugging-rate-limits") {
                let store = store()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                return window(model(store), .rateLimits, sync: previewSync(Self.syncedStatus, source: .github))
            },
            State(name: "settings-debugging-rate-limits-mock") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .rateLimits)
            },
        ]
    }

    /// Repositories as a team might keep them: acme/api, acme/web and globex/billing watched,
    /// acme/docs and acme/legacy-billing kept with watching off, the last with nothing in the
    /// index; shorthands for two; and "Code, tests, docs" for acme/web alone.
    static func repositoryStore() -> ConfigurationStore {
        let store = store()
        _ = try? store.prepare(author: .app)
        for name in ["acme/api", "acme/web", "globex/billing"] { _ = try? store.setRepositoryWatched(name, true, author: .settingsWindow) }
        for name in ["acme/docs", "acme/legacy-billing"] { _ = try? store.setRepositoryWatched(name, false, author: .settingsWindow) }
        _ = try? store.setShorthand(.repository, for: "acme/api", to: "API", author: .settingsWindow)
        _ = try? store.setShorthand(.repository, for: "acme/web", to: "Web", author: .settingsWindow)
        _ = try? store.chooseSizeBreakdown(FileKindsFile.codeTestsDocsID, for: "acme/web", author: .settingsWindow)
        return store
    }

    /// "Code, tests, docs" for every repository, "Total only" for acme/docs, and a breakdown of
    /// a team's own, "Web, API, generated", with its kinds, for acme/web: what a person or an
    /// agent adds with `ctl file-kinds set` and `ctl size-breakdowns set`.
    static func sizeBreakdownStore() -> ConfigurationStore {
        let store = store()
        _ = try? store.prepare(author: .app)
        _ = try? store.defineFileKind(FileKind(id: "generated", name: "Generated", icon: "gearshape.2",
                                               description: "Written by a tool, not by hand",
                                               paths: ["**/__generated__/**", "*.generated.*"]), position: 1, author: .commandLine)
        _ = try? store.defineFileKind(FileKind(id: "web", name: "Web", icon: "globe", paths: ["web/**", "app/**"]), position: 2, author: .commandLine)
        _ = try? store.defineFileKind(FileKind(id: "api", name: "API", icon: "server.rack", paths: ["api/**", "internal/**"]), position: 3, author: .commandLine)
        _ = try? store.defineSizeBreakdown(SizeBreakdown(id: "web-api-generated", name: "Web, API, generated",
                                                         kinds: ["web", "api", "generated", "other"]), author: .commandLine)
        _ = try? store.chooseSizeBreakdown(FileKindsFile.codeTestsDocsID, author: .settingsWindow)
        _ = try? store.chooseSizeBreakdown("web-api-generated", for: "acme/web", author: .settingsWindow)
        _ = try? store.chooseSizeBreakdown(FileKindsFile.totalOnlyID, for: "acme/docs", author: .settingsWindow)
        return store
    }

    /// The tool as an installed copy in /Applications has it. A placeholder, never this Mac's.
    static let placeholderTool = CommandLineTool(url: URL(filePath: "/Applications/PR Inspector.app/Contents/Helpers/pr-inspector-ctl"))

    /// A sync that has run a while, with placeholder counts.
    static var syncedStatus: GitHubSyncStatus {
        var status = GitHubSyncStatus()
        status.hasLogin = true
        status.accountLogin = "robin-quill"
        status.lastSuccessAt = MockWorld.now.addingTimeInterval(-4 * 60)
        status.lastListAt = MockWorld.now.addingTimeInterval(-4 * 60)
        status.lastRun.graphQLRequests = 3
        status.lastRun.graphQLPoints = 3
        status.lastRun.restRequests = 14
        status.lastRun.restNotModified = 9
        status.session = status.lastRun + status.lastRun
        status.pullRequestCount = 42
        status.detailedCount = 40
        status.rateLimits["graphql"] = RateLimitReading(resource: "graphql", limit: 5000, remaining: 4870,
                                                        resetAt: MockWorld.now.addingTimeInterval(40 * 60), readAt: MockWorld.now)
        status.rateLimits["core"] = RateLimitReading(resource: "core", limit: 5000, remaining: 4931,
                                                     resetAt: MockWorld.now.addingTimeInterval(22 * 60), readAt: MockWorld.now)
        return status
    }
}
