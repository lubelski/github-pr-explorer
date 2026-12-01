import PRInspectorCore
import SwiftUI

// Settings, Repositories (Figma rows F.10 A and F.15 A). The owner: "promote 'watched
// repositories' to some kind of management table with toggles". It is the system's table: a
// switch to watch each repository, its name, its open pull requests, when it was last read and
// its shorthand, with the columns sorting, and + and − under it to add and take away. A
// repository opens a page of its own from its row, with a way back, which holds everything set
// for that one repository.
//
// What the table holds is `watchedRepositories` and `unwatchedRepositories` in `settings.json`
// (`RepositoryEntry`). The counts and times come from the index, never the network.

/// The index's pull requests and the moment ages are measured from, for Settings: the window's
/// index, or the mock world's, and the sync's clock while the source is GitHub, or the mock
/// world's moment.
@MainActor
struct RepositoryFacts {
    let pullRequests: [PullRequest]
    let now: Date
    /// When the sync last listed the pull requests in full, while the source is GitHub.
    let listedAt: Date?

    init(context: SettingsContext) {
        pullRequests = (context.index?() ?? context.world.index).allPullRequests
        let github = context.sync.source == .github
        now = github ? context.sync.now : context.world.now
        listedAt = github ? context.sync.status?.lastListAt : nil
    }

    func rows(_ snapshot: ConfigurationSnapshot) -> [RepositoryRow] {
        RepositoryTable.rows(settings: snapshot.settings, shorthands: snapshot.shorthands, pullRequests: pullRequests, listedAt: listedAt)
    }

    /// "2 min ago", or "Never".
    func lastSyncText(_ row: RepositoryRow) -> String {
        row.lastSync.map { RelativeAge.ago($0, now: now) } ?? "Never"
    }

    /// The repositories the index knows, by name, offered when one is added.
    var knownRepositories: [String] {
        Array(Set(pullRequests.map(\.repository.fullName))).sorted { $0.lowercased() < $1.lowercased() }
    }
}

struct RepositoriesSettingsView: View {
    let configuration: ConfigurationModel
    let context: SettingsContext
    let navigation: SettingsNavigation
    @State private var selection: Set<RepositoryRow.ID> = []
    @State private var sortOrder = [KeyPathComparator(\RepositoryRow.nameKey)]
    @State private var isAdding = false

    var body: some View {
        let facts = RepositoryFacts(context: context)
        let snapshot = configuration.snapshot
        let rows = facts.rows(snapshot).sorted(using: sortOrder)
        VStack(alignment: .leading, spacing: 10) {
            Text((rows.isEmpty ? "" : RepositoryTable.countLine(rows) + ". ")
                 + "A watched repository has every open pull request in it kept on this Mac, not only the ones that involve you.")
                .fixedSize(horizontal: false, vertical: true)
            ForEach(snapshot.problems.filter { $0.file == ConfigurationSettings.fileName && $0.path.contains("atchedRepositories") }, id: \.self) {
                ProblemRow(problem: $0, configuration: configuration)
            }
            VStack(spacing: 0) {
                table(rows, facts: facts)
                Divider()
                addAndRemove(facts: facts)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Style.hairline))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            FileFootnote(text: "Saved in settings.json as watchedRepositories and unwatchedRepositories. pr-inspector-ctl repositories changes them too. The open count and the last sync come from the pull requests on this Mac.")
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func table(_ rows: [RepositoryRow], facts: RepositoryFacts) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Watch", value: \.watchedKey) { row in
                Toggle(isOn: Binding(get: { row.isWatched }, set: { configuration.setRepositoryWatched(row.name, $0) })) {
                    Text("Watch \(row.name)")
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            }
            .width(52)
            TableColumn("Repository", value: \.nameKey) { row in
                Text(verbatim: row.name)
                    .font(.body.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.name)
            }
            .width(min: 140, ideal: 220)
            TableColumn("Open", value: \.openCount) { row in
                Text(row.openCount == 0 ? "–" : row.openCount.formatted())
                    .monospacedDigit()
                    .foregroundStyle(row.openCount == 0 ? .tertiary : .primary)
            }
            .width(min: 44, ideal: 56)
            TableColumn("Last Sync", value: \.lastSyncKey) { row in
                Text(facts.lastSyncText(row))
                    .foregroundStyle(row.lastSync == nil ? .tertiary : .secondary)
            }
            .width(min: 80, ideal: 110)
            // The last column ends in the way to the repository's page, so every row shows it.
            TableColumn("Shorthand", value: \.shorthandKey) { row in
                HStack(spacing: 6) {
                    Text(row.shorthand ?? "–")
                        .foregroundStyle(row.shorthand == nil ? .tertiary : .primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        navigation.openRepository(row.name)
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .buttonStyle(.borderless)
                    .help("Open \(row.name)'s page")
                    .accessibilityLabel("Open \(row.name)'s page")
                }
                // The table's last column runs under its edge; this keeps the chevron clear of it.
                .padding(.trailing, 10)
            }
            .width(min: 90, ideal: 120)
        }
        .contextMenu(forSelectionType: RepositoryRow.ID.self) { ids in
            if ids.count == 1, let id = ids.first, let row = rows.first(where: { $0.id == id }) {
                Button("Open Page") { navigation.openRepository(row.name) }
                Divider()
            }
            if !ids.isEmpty {
                Button(ids.count == 1 ? "Remove from Repositories" : "Remove \(ids.count) from Repositories") {
                    remove(ids, from: rows)
                }
            }
        } primaryAction: { ids in
            // A double-click or Return on one repository opens its page.
            if ids.count == 1, let id = ids.first, let row = rows.first(where: { $0.id == id }) { navigation.openRepository(row.name) }
        }
        // With no rows the stripes would run behind the empty state.
        .alternatingRowBackgrounds(rows.isEmpty ? .disabled : .enabled)
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView {
                    Label("No Repositories", systemImage: "books.vertical")
                } description: {
                    Text("Only the pull requests that involve you are kept on this Mac. Add a repository with + to keep every open pull request in it.")
                }
            }
        }
    }

    /// + and − under the table, as Mac tables have them.
    private func addAndRemove(facts: RepositoryFacts) -> some View {
        HStack(spacing: 0) {
            Button {
                isAdding = true
            } label: {
                Image(systemName: "plus").frame(width: 24, height: 20)
            }
            .help("Add a repository, watched")
            .popover(isPresented: $isAdding, arrowEdge: .bottom) {
                AddRepositoryPopover(
                    known: facts.knownRepositories.filter { configuration.snapshot.settings.repositoryEntry(named: $0) == nil },
                    configuration: configuration) { isAdding = false }
            }
            Divider().frame(height: 16)
            Button {
                remove(selection, from: facts.rows(configuration.snapshot))
            } label: {
                Image(systemName: "minus").frame(width: 24, height: 20)
            }
            .disabled(selection.isEmpty)
            .help("Take the selected repositories out of Repositories. Their shorthands and size breakdowns stay.")
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func remove(_ ids: Set<RepositoryRow.ID>, from rows: [RepositoryRow]) {
        configuration.removeRepositories(rows.filter { ids.contains($0.id) }.map(\.name))
        selection.subtract(ids)
    }
}

/// What + opens: a repository, typed or picked from the ones the index knows, added watched.
struct AddRepositoryPopover: View {
    let known: [String]
    let configuration: ConfigurationModel
    let done: () -> Void
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add a Repository").font(.headline)
            Text("It is watched: every open pull request in it is kept on this Mac.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                TextField("owner/name", text: $name, prompt: Text("owner/name"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .onSubmit(add)
                if !known.isEmpty {
                    Menu {
                        ForEach(known.prefix(60), id: \.self) { repository in
                            Button(repository) { name = repository }
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Pick a repository the app knows")
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: done)
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private var canAdd: Bool { Repository.isPlainName(trimmed) }

    private func add() {
        guard canAdd else { return }
        if configuration.setRepositoryWatched(trimmed, true) { done() }
    }
}

// MARK: - One repository's page

/// One repository's page (Figma F.15 A): everything set for it in one place, with a way back to
/// the table. Watch is `watchedRepositories`, the shorthand `shorthands.json`, the size breakdown
/// `sizeBreakdownByRepository`; the open count and the last sync come from the index. Open on
/// GitHub hands the repository's address to the browser.
struct RepositoryPageView: View {
    let name: String
    let configuration: ConfigurationModel
    let context: SettingsContext
    let navigation: SettingsNavigation
    @Environment(\.gitHubOpener) private var gitHubOpener

    var body: some View {
        let facts = RepositoryFacts(context: context)
        let snapshot = configuration.snapshot
        let row = facts.rows(snapshot).first { $0.id == name.lowercased() }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    navigation.closeRepository()
                } label: {
                    Label("Repositories", systemImage: "chevron.backward")
                }
                .buttonStyle(.link)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back to Repositories (Command-[)")
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: row?.name ?? name)
                        .font(.title2.weight(.semibold))
                        .textSelection(.enabled)
                    Spacer()
                    if let repository = row?.repository {
                        Button {
                            gitHubOpener.open(GitHubAddress.repository(repository))
                        } label: {
                            HStack(spacing: 4) {
                                Text("Open on GitHub")
                                Image(systemName: "arrow.up.right").imageScale(.small)
                            }
                        }
                        .help(GitHubAddress.repository(repository).absoluteString)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            if let row {
                form(row, snapshot: snapshot, facts: facts)
            } else {
                ContentUnavailableView {
                    Label("Not in Repositories", systemImage: "books.vertical")
                } description: {
                    Text("\(name) was taken out of Repositories, here, in settings.json or from the command line.")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func form(_ row: RepositoryRow, snapshot: ConfigurationSnapshot, facts: RepositoryFacts) -> some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { row.isWatched }, set: { configuration.setRepositoryWatched(row.name, $0) })) {
                    Text("Watch")
                    Text("Every open pull request in it is kept on this Mac, not only the ones that involve you.")
                }
                RepositoryShorthandField(repository: row.name, shorthand: row.shorthand, configuration: configuration)
                Picker(selection: Binding<String?>(
                    get: { row.sizeBreakdown },
                    set: { id in
                        if let id { configuration.chooseSizeBreakdown(id, for: row.name) } else { configuration.clearSizeBreakdown(for: row.name) }
                    })) {
                    Text("As every repository: \(snapshot.sizeBreakdownEverywhere.name)").tag(String?.none)
                    Divider()
                    ForEach(snapshot.fileKinds.breakdowns) { breakdown in
                        Text(breakdown.name).tag(String?.some(breakdown.id))
                    }
                    if let own = row.sizeBreakdown, snapshot.fileKinds.breakdown(id: own) == nil {
                        Text(own == FileKindsFile.totalOnlyID ? SizeBreakdown.totalOnly.name : "\(own) (missing)").tag(String?.some(own))
                    }
                } label: {
                    Text("Size breakdown")
                    Text("How the Size column splits this repository's pull requests. Size Breakdowns sets the one for every repository.")
                }
                LabeledContent("Open pull requests", value: row.openCount.formatted())
                LabeledContent("Last sync", value: facts.lastSyncText(row))
            } footer: {
                FileFootnote(text: "Watch is saved in settings.json, the shorthand in shorthands.json, and the size breakdown in settings.json as sizeBreakdownByRepository. pr-inspector-ctl repositories, shorthands and size-breakdowns change them too.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
        }
        .formStyle(.grouped)
    }
}

/// A repository's shorthand on its page: the field, saved on Return. An empty field takes the
/// shorthand away, as Remove does in Shorthands.
struct RepositoryShorthandField: View {
    let repository: String
    let shorthand: String?
    let configuration: ConfigurationModel
    @State private var text: String

    init(repository: String, shorthand: String?, configuration: ConfigurationModel) {
        self.repository = repository
        self.shorthand = shorthand
        self.configuration = configuration
        _text = State(initialValue: shorthand ?? "")
    }

    var body: some View {
        LabeledContent {
            TextField("Shorthand", text: $text, prompt: Text("None"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
                .onSubmit(save)
                .accessibilityLabel("Shorthand for \(repository)")
        } label: {
            Text("Shorthand")
            Text("Shown in place of the full name where room is short. Press Return to keep it.")
        }
        .onChange(of: shorthand) { _, new in text = new ?? "" }
    }

    private func save() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            if shorthand != nil { configuration.removeShorthand(.repository, for: repository) }
        } else if trimmed != shorthand {
            configuration.setShorthand(.repository, for: repository, to: trimmed)
        }
    }
}
