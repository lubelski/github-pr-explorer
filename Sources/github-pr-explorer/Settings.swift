import AppKit
import GitHubPRExplorerCore
import SwiftUI

/// The sections of Settings, in the order its list of sections shows them.
///
/// Experiments is second to last and Debugging is always last. A new section goes above
/// Experiments, with its view in `SettingsSectionView`.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case layouts
    case history
    case github
    case shorthands
    case savedFilters
    case experiments
    case debugging

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .layouts: "Layouts"
        case .history: "History"
        case .github: "GitHub"
        case .shorthands: "Shorthands"
        case .savedFilters: "Saved Filters"
        case .experiments: "Experiments"
        case .debugging: "Debugging"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .layouts: "rectangle.split.3x1"
        case .history: "clock.arrow.circlepath"
        case .github: "arrow.triangle.pull"
        case .shorthands: "character.textbox"
        case .savedFilters: "line.3.horizontal.decrease.circle"
        case .experiments: "flask"
        case .debugging: "ladybug"
        }
    }
}

/// What Settings needs besides the configuration: what Debugging reports, the updater for
/// General's Updates group, and the sync for the GitHub section.
struct SettingsContext {
    var build: BuildInfo
    var world: MockWorld
    var updater: AppUpdater
    var sync: SyncModel
    /// The index the main window shows, for the repositories and people Shorthands offers.
    /// Without one, the mock world's.
    var index: (@MainActor () -> any PullRequestIndex)?
    /// The main window's clock, for the counts Saved Filters shows. Without one, the mock world's.
    var now: (@MainActor () -> Date)?
    /// The saved filter Saved Filters starts with selected, for a render, which cannot select
    /// through the list itself.
    var savedFilterSelection: String?
}

/// One section of Settings, as its pane in the main window shows it.
struct SettingsSectionView: View {
    let section: SettingsSection
    let configuration: ConfigurationModel
    let context: SettingsContext

    var body: some View {
        switch section {
        case .general: GeneralSettingsView(configuration: configuration, context: context)
        case .layouts: LayoutsSettingsView(configuration: configuration)
        case .history: HistorySettingsView(configuration: configuration)
        case .github: GitHubSettingsView(configuration: configuration, sync: context.sync)
        case .shorthands: ShorthandsSettingsView(configuration: configuration,
                                                 candidates: ShorthandCandidates(index: context.index?() ?? context.world.index))
        case .savedFilters: SavedFiltersSettingsView(configuration: configuration, index: context.index?() ?? context.world.index,
                                                     now: context.now?() ?? MockWorld.now, selection: context.savedFilterSelection)
        case .experiments: ExperimentsSettingsView(configuration: configuration)
        case .debugging: DebuggingSettingsView(configuration: configuration, context: context)
        }
    }
}

/// Opens Settings on a section, or on its list of sections when nil. Settings is panes of the
/// main window, which sets this in its environment.
struct OpenSettingsSectionAction {
    let open: @MainActor (SettingsSection?) -> Void

    @MainActor func callAsFunction(_ section: SettingsSection? = nil) { open(section) }
}

extension EnvironmentValues {
    @Entry var openSettingsSection: OpenSettingsSectionAction?
}

/// Where a section's values are kept, as a line at the foot of its form.
struct FileFootnote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettingsView: View {
    let configuration: ConfigurationModel
    let context: SettingsContext
    @Environment(\.isRenderingPreview) private var rendering

    var body: some View {
        let settings = configuration.snapshot.settings
        Form {
            Section {
                Picker(selection: Binding(get: { settings.appearance }, set: { configuration.setAppearance($0) })) {
                    ForEach(Appearance.allCases, id: \.self) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                } label: {
                    Text("Appearance")
                    Text("System follows the Mac's light or dark setting.")
                }
                .pickerStyle(.segmented)
                Picker(selection: Binding(get: { configuration.snapshot.defaultLayout.id }, set: { configuration.setDefaultLayout($0) })) {
                    ForEach(configuration.snapshot.layouts) { entry in
                        Text(entry.layout.name).tag(entry.id)
                    }
                } label: {
                    Text("Default layout")
                    Text("Every pull request page opens with it. The Layout menu under the cog in the title bar changes only the window you are in.")
                    // Only with lifting on and the default still Decision first.
                    if configuration.snapshot.pageDefaultLayout.id != configuration.snapshot.defaultLayout.id {
                        Text("While the experiment \(Experiment.paneStackWindow.title) is on, pages open with \(configuration.snapshot.pageDefaultLayout.name) instead, so the diff can use its Files tab as navigation. Choose another layout here to use that one.")
                    }
                }
                Toggle(isOn: Binding(get: { settings.hidesBotEventsInActivity }, set: { configuration.setHidesBotEvents($0) })) {
                    Text("Hide bot events in Activity at first")
                    Text("Events from bots are folded into one row, which opens with Show.")
                }
            } footer: {
                FileFootnote(text: "Saved in settings.json in the configuration folder. Editing that file, or `github-pr-explorer-ctl config set`, changes these too.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
            // Only a release build can update itself, so only it shows Updates. A render shows
            // the group as a release build would.
            if context.updater.isAvailable || rendering {
                updatesSection(settings)
            }
            if let problem = configuration.snapshot.problems.first(where: { $0.file == ConfigurationSettings.fileName }) {
                Section {
                    ProblemRow(problem: problem, configuration: configuration)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func updatesSection(_ settings: ConfigurationSettings) -> some View {
        Section {
            Toggle(isOn: Binding(get: { settings.updatesAutomatically }, set: { configuration.setUpdatesAutomatically($0) })) {
                Text("Update automatically")
                Text("Checks about once a day and downloads a newer release. Restart to update shows in the title bar, and the update installs when the app quits.")
            }
            LabeledContent {
                Button(AppUpdater.checkTitle) { context.updater.checkForUpdates() }
                    .disabled(!context.updater.canCheck && !rendering)
            } label: {
                Text("Version")
                Text(context.build.summary)
            }
        } header: {
            Text("Updates")
        } footer: {
            FileFootnote(text: "Update automatically is saved in settings.json as updatesAutomatically. Check for Updates is also in the app menu.")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        }
    }
}

/// Features being tried, each a switch, off until turned on. See `Experiment`.
struct ExperimentsSettingsView: View {
    let configuration: ConfigurationModel

    var body: some View {
        if Experiment.allCases.isEmpty {
            ContentUnavailableView {
                Label("No Experiments Right Now", systemImage: "flask")
            } description: {
                Text("A feature being tried shows here as a switch, off until you turn it on. Its switch is saved in settings.json under experiments.")
            }
        } else {
            Form {
                Section {
                    ForEach(Experiment.allCases) { experiment in
                        Toggle(isOn: Binding(
                            get: { configuration.snapshot.settings.isOn(experiment) },
                            set: { configuration.setExperiment(experiment, on: $0) })) {
                            Text(experiment.title)
                            Text(experiment.summary)
                        }
                    }
                } footer: {
                    FileFootnote(text: "Saved in settings.json under experiments. With a switch off, the app is as it was.")
                }
            }
            .formStyle(.grouped)
        }
    }
}

/// One file that failed: the file, where in it, what is wrong, and what the app does about it.
struct ProblemRow: View {
    let problem: ConfigurationProblem
    let configuration: ConfigurationModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(problem.path.isEmpty ? problem.file : "\(problem.file), at \(problem.path)")
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                Text(problem.problem)
                    .fixedSize(horizontal: false, vertical: true)
                if !problem.consequence.isEmpty {
                    Text(problem.consequence)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if !problem.file.hasPrefix("built in") {
                Button("Show in Finder") { configuration.showInFinder(problem.file) }
            }
        }
    }
}
