import AppKit
import PRInspectorCore
import SwiftUI

/// The sections of Settings, as its sidebar lists them.
///
/// Experiments is second to last and Debugging is always last. A new section goes above
/// Experiments, with its view in `SettingsSectionView`.
///
/// Debugging is a group, not a section: it holds Sync, History and Rate Limits, nested under it
/// in the sidebar (Figma row F.10 B). Choosing Debugging itself shows its first section. A
/// second level of the app's own sections nests in the sidebar this way; a thing a person made,
/// such as a repository, opens a page from its table instead (F.15 A).
enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case github
    case repositories
    case sizeBreakdowns
    case shorthands
    case commandLineTool
    case experiments
    case debugging
    /// What Debugging showed before it had sections of its own: the build, the mock world, the
    /// sync, the configuration folder and the problems since launch.
    case sync
    case history
    case rateLimits

    var id: String { rawValue }

    /// The sidebar's rows, in order. Debugging's sections are its `children`.
    static let sidebar: [SettingsSection] = [.general, .github, .repositories, .sizeBreakdowns, .shorthands,
                                             .commandLineTool, .experiments, .debugging]

    /// The sections nested under this one in the sidebar.
    var children: [SettingsSection] {
        self == .debugging ? [.sync, .history, .rateLimits] : []
    }

    /// The group this section is nested in, if any.
    var parent: SettingsSection? {
        Self.sidebar.first { $0.children.contains(self) }
    }

    /// The section that shows when this one is chosen: a group's first section, or itself.
    var shown: SettingsSection { children.first ?? self }

    var title: String {
        switch self {
        case .general: "General"
        case .github: "GitHub"
        case .repositories: "Repositories"
        case .sizeBreakdowns: "Size Breakdowns"
        case .shorthands: "Shorthands"
        case .commandLineTool: "Command Line Tool"
        case .experiments: "Experiments"
        case .debugging: "Debugging"
        case .sync: "Sync"
        case .history: "History"
        case .rateLimits: "Rate Limits"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .github: "arrow.triangle.pull"
        case .repositories: "books.vertical"
        case .sizeBreakdowns: "chart.bar.doc.horizontal"
        case .shorthands: "character.textbox"
        case .commandLineTool: "terminal"
        case .experiments: "flask"
        case .debugging: "ladybug"
        case .sync: "arrow.triangle.2.circlepath"
        case .history: "clock.arrow.circlepath"
        case .rateLimits: "gauge.with.dots.needle.33percent"
        }
    }
}

/// What Settings needs besides the configuration: what Debugging reports, the updater for
/// General's Updates group, the sync for the GitHub section and Debugging's, and the index for
/// the repositories' open counts and the names Shorthands offers.
struct SettingsContext {
    var build: BuildInfo
    var world: MockWorld
    var updater: AppUpdater
    var sync: SyncModel
    /// The index the main window shows, for the repositories and people Shorthands offers.
    /// Without one, the mock world's.
    var index: (@MainActor () -> any PullRequestIndex)?
    /// `pr-inspector-ctl` in the running app's bundle, for Command Line Tool. Nil when the app
    /// runs without a bundle, as from `swift run` or the windowless renderer.
    var commandLineTool: CommandLineTool?
}

/// One section of Settings, as its window shows it.
struct SettingsSectionView: View {
    let section: SettingsSection
    let configuration: ConfigurationModel
    let context: SettingsContext
    let navigation: SettingsNavigation

    var body: some View {
        switch section.shown {
        case .general: GeneralSettingsView(configuration: configuration, context: context)
        case .github: GitHubSettingsView(configuration: configuration, sync: context.sync)
        case .repositories:
            if let name = navigation.repository {
                RepositoryPageView(name: name, configuration: configuration, context: context, navigation: navigation)
            } else {
                RepositoriesSettingsView(configuration: configuration, context: context, navigation: navigation)
            }
        case .sizeBreakdowns: SizeBreakdownsSettingsView(configuration: configuration,
                                                         repositories: ShorthandCandidates(index: context.index?() ?? context.world.index).repositories)
        case .shorthands: ShorthandsSettingsView(configuration: configuration,
                                                 candidates: ShorthandCandidates(index: context.index?() ?? context.world.index))
        case .commandLineTool: CommandLineToolSettingsView(tool: context.commandLineTool)
        case .experiments: ExperimentsSettingsView(configuration: configuration)
        case .debugging, .sync: DebuggingSettingsView(configuration: configuration, context: context)
        case .history: HistorySettingsView(configuration: configuration)
        case .rateLimits: RateLimitsSettingsView(sync: context.sync)
        }
    }
}

/// Opens the Settings window on a section, or on the section it last showed when nil, or brings
/// it forward. The main window sets this in its environment.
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
            } footer: {
                FileFootnote(text: "Saved in settings.json in the configuration folder. Editing that file, or `pr-inspector-ctl config set`, changes these too.")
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
