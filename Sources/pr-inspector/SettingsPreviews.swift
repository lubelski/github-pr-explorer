import AppKit
import PRInspectorCore
import SwiftUI

/// Settings' render states, for `--render-previews`: each section in the Settings sheet, drawn
/// over the main window. Each fills a temporary configuration
/// folder of its own, made for the render and removed afterwards. A render never reads or writes
/// the real folder under ~/Library, nor the preferences.
///
/// Versions are dated a fixed time before the mock world's `now`, and History measures from
/// that moment, so the images read the same on every run.
@MainActor
enum SettingsPreviews {
    /// The window the sections are drawn over: the main window's width in its own renders
    /// (`ListAndDetailsPreviews.size`), tall enough for the sheet.
    nonisolated static let size = CGSize(width: settingsWidth, height: 740)
    nonisolated static let settingsWidth: CGFloat = 1480

    struct State {
        let name: String
        var size = CGSize(width: 900, height: 620)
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

    /// The window with Settings open on `section`, over the configuration `model` holds.
    static func window(_ model: ConfigurationModel, _ section: SettingsSection, sync: SyncModel = previewSync(),
                       commandLineTool: CommandLineTool? = nil, sheetHeight: CGFloat? = nil) -> AnyView {
        let world = MockWorld.standard
        let app = AppModel(index: world.index, now: world.now, build: .preview)
        app.apply(model.snapshot, previous: nil)
        let windowSelection = MainWindowSelectionModel(model: app)
        windowSelection.show(.pullRequests)
        let context = SettingsContext(build: .preview, world: world, updater: .unavailable(), sync: sync,
                                      index: { [app] in app.index }, commandLineTool: commandLineTool)
        let settings = SettingsSheetContext(configuration: model, context: context)
        let window = ListAndDetailsWindowView(model: app, windowSelection: windowSelection, settingsPresenter: SettingsPresenter(),
                                              updater: .unavailable(), settings: settings)
        return withSheet(AnyView(window), section: section, settings: settings, height: sheetHeight ?? drawingSheetHeight)
    }

    /// A window with Settings drawn over it on `section`. A sheet is a window of its own, which
    /// an offscreen render cannot attach, so it is drawn in the window's content instead: at the
    /// top, centered, with rounded corners and a shadow, as a sheet sits.
    static func withSheet(_ window: AnyView, section: SettingsSection, settings: SettingsSheetContext,
                          height: CGFloat = SettingsSheet.size.height) -> AnyView {
        let presenter = SettingsPresenter(section: section)
        presenter.isPresented = true
        let shape = RoundedRectangle(cornerRadius: 12)
        return AnyView(window
            .overlay(alignment: .top) {
                SettingsSheet(presenter: presenter, settings: settings,
                              size: CGSize(width: SettingsSheet.size.width, height: height))
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Style.hairline))
                    .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
                    .padding(.top, 6)
            }
            .environment(\.historyNow, MockWorld.now))
    }

    /// The sheet's height for the state being drawn.
    private static var drawingSheetHeight = SettingsSheet.size.height

    /// Each section's state: the sheet over the main window, the window as tall as the sheet
    /// needs. A tall section has a taller sheet, to show the whole section.
    static func states() -> [State] {
        sectionStates().map { state in
            let sheetHeight = state.size.height
            return State(name: state.name, size: CGSize(width: settingsWidth, height: sheetHeight + 120)) {
                drawingSheetHeight = sheetHeight
                defer { drawingSheetHeight = SettingsSheet.size.height }
                return state.view()
            }
        }
    }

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
            State(name: "settings-history") {
                let store = usedStore()
                let versions = (try? store.versions()) ?? []
                // Bring back settings.json as it was before the sync interval changed, as a version.
                if versions.count > 3 { _ = try? store.restore(versions[3].id, file: "settings.json", author: .settingsWindow) }
                return window(model(store) { model in
                    model.selectedVersionID = model.versions.first { $0.summary.hasPrefix("Changed") || $0.summary.hasPrefix("Added") }?.id
                }, .history)
            },
            State(name: "settings-history-latest") {
                window(model(usedStore()), .history)
            },
            State(name: "settings-history-unavailable") {
                let store = store(gitPath: "/nonexistent/git")
                return window(model(store), .history)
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
            State(name: "settings-github-on", size: CGSize(width: 900, height: 900)) {
                let store = store()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                _ = try? store.set(key: "watchedRepositories", value: "acme/api,acme/web", author: .settingsWindow)
                return window(model(store), .github, sync: previewSync(Self.syncedStatus, source: .github))
            },
            State(name: "settings-github-gh-missing", size: CGSize(width: 900, height: 900)) {
                let store = store()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                var status = GitHubSyncStatus()
                status.hasLogin = false
                status.problem = .ghMissing
                return window(model(store), .github, sync: previewSync(status, ghPath: nil, source: .github))
            },
            State(name: "settings-github-rate-limited", size: CGSize(width: 900, height: 900)) {
                let store = store()
                _ = try? store.set(key: "pullRequestSource", value: "github", author: .settingsWindow)
                var status = Self.syncedStatus
                status.problem = .rateLimited(until: MockWorld.now.addingTimeInterval(38 * 60))
                return window(model(store), .github, sync: previewSync(status, source: .github))
            },
            // Shorthands (MAC-73): none, several, and two things that share one.
            State(name: "settings-shorthands-empty") {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .shorthands)
            },
            State(name: "settings-shorthands", size: CGSize(width: 900, height: 900)) {
                window(model(shorthandStore()), .shorthands)
            },
            State(name: "settings-shorthands-clash", size: CGSize(width: 900, height: 900)) {
                window(model(shorthandStore([(.repository, "acme/docs", "Web")])), .shorthands)
            },
            // Size Breakdowns (MAC-184): as shipped, and with a breakdown chosen for every
            // repository, one of a repository's own, and a breakdown made in the file.
            State(name: "settings-size-breakdowns", size: CGSize(width: 900, height: 1100)) {
                let store = store()
                _ = try? store.prepare(author: .app)
                return window(model(store), .sizeBreakdowns)
            },
            State(name: "settings-size-breakdowns-chosen", size: CGSize(width: 900, height: 1480)) {
                window(model(sizeBreakdownStore()), .sizeBreakdowns)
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
            // Taller than the window, to show the whole section.
            State(name: "settings-debugging", size: CGSize(width: 900, height: 1240)) {
                window(model(usedStore()), .debugging)
            },
            State(name: "settings-debugging-problems", size: CGSize(width: 900, height: 1460)) {
                let store = usedStore()
                let model = model(store)
                write(#"{"formatVersion": 1, "shorthands": [{"kind": "label", "for": "bug", "shorthand": "Bug"}]}"#,
                      "shorthands.json", in: store)
                model.reloadFromDisk()
                return window(model, .debugging)
            },
        ]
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
        status.pullRequestCount = 42
        status.detailedCount = 40
        status.rateLimits["graphql"] = RateLimitReading(resource: "graphql", limit: 5000, remaining: 4870,
                                                        resetAt: MockWorld.now.addingTimeInterval(40 * 60), readAt: MockWorld.now)
        status.rateLimits["core"] = RateLimitReading(resource: "core", limit: 5000, remaining: 4931,
                                                     resetAt: MockWorld.now.addingTimeInterval(22 * 60), readAt: MockWorld.now)
        return status
    }
}
