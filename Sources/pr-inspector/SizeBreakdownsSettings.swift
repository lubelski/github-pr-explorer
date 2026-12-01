import PRInspectorCore
import SwiftUI

/// Settings, Size Breakdowns (Figma row F.15): which breakdown the list's Size column shows, for
/// every repository and for a repository of its own, then the breakdowns and the kinds of file
/// they are made of, read only. The choice is `sizeBreakdown` and `sizeBreakdownByRepository` in
/// `settings.json`; the kinds and breakdowns are `file-kinds.json`, which a person or an agent
/// edits, or `ctl file-kinds` and `ctl size-breakdowns` change. A repository in Settings,
/// Repositories also sets its own on its page; the list here holds every repository with one,
/// whether Repositories lists it or not, so none is out of sight. The breakdowns and kinds are
/// shown, not edited, as F.15 B proposes for this round.
struct SizeBreakdownsSettingsView: View {
    let configuration: ConfigurationModel
    /// Repositories the index knows, offered when one is given a breakdown of its own.
    let repositories: [String]

    var body: some View {
        let snapshot = configuration.snapshot
        let kinds = snapshot.fileKinds
        let settings = snapshot.settings
        Form {
            Section {
                Text("The Size column shows each pull request's files and the lines added and removed as one total. A breakdown adds a line for each kind of file, then the sum under a rule.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            let problems = snapshot.problems.filter {
                $0.file == FileKindsFile.fileName || ($0.file == ConfigurationSettings.fileName && $0.path.hasPrefix("sizeBreakdown"))
            }
            if !problems.isEmpty {
                Section {
                    ForEach(problems, id: \.self) { ProblemRow(problem: $0, configuration: configuration) }
                }
            }
            Section {
                Picker(selection: Binding(get: { settings.sizeBreakdown },
                                          set: { configuration.chooseSizeBreakdown($0) })) {
                    breakdownChoices(kinds, current: settings.sizeBreakdown)
                } label: {
                    Text("Every repository")
                    Text("Unless a repository below has its own.")
                }
            } header: {
                Text("Size breakdown")
            }
            Section {
                let own = settings.sizeBreakdownByRepository.keys.sorted { $0.lowercased() < $1.lowercased() }
                if own.isEmpty {
                    Text("None yet. Each repository shows the breakdown above.").foregroundStyle(.secondary)
                }
                ForEach(own, id: \.self) { repository in
                    let id = settings.sizeBreakdownByRepository[repository] ?? ""
                    HStack(spacing: 10) {
                        Text(verbatim: repository)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Picker(selection: Binding(get: { id }, set: { configuration.chooseSizeBreakdown($0, for: repository) })) {
                            breakdownChoices(kinds, current: id)
                        } label: {
                            Text("Size breakdown for \(repository)")
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button {
                            configuration.clearSizeBreakdown(for: repository)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("\(repository) shows the breakdown for every repository again")
                    }
                }
                NewRepositorySizeBreakdownRow(
                    repositories: repositories.filter { name in !own.contains { $0.lowercased() == name.lowercased() } },
                    kinds: kinds, configuration: configuration)
            } header: {
                Text("Repositories with their own")
            } footer: {
                FileFootnote(text: "A repository in Repositories sets this on its own page too.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            Section {
                ForEach(kinds.breakdowns) { breakdown in
                    SizeBreakdownRow(breakdown: breakdown, kinds: kinds)
                }
            } header: {
                Text("Breakdowns")
            } footer: {
                FileFootnote(text: FileKinds.breakdownExplanation)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            Section {
                ForEach(kinds.kinds) { kind in
                    FileKindRow(kind: kind)
                }
            } header: {
                Text("Kinds of file")
            } footer: {
                FileFootnote(text: kinds.explanation + " The pull request window shows them as " + kinds.displayKinds.map(\.name).joined(separator: ", ") + ", the file's display order.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            Section {
                FileFootnote(text: "Which breakdown shows is saved in settings.json. The breakdowns and the kinds of file are file-kinds.json in the configuration folder: to make your own, add them to that file, or use `pr-inspector-ctl size-breakdowns set` and `file-kinds set`. Settings shows them and does not edit them yet.")
            }
        }
        .formStyle(.grouped)
    }

    /// Every breakdown, and the one chosen when the kinds file does not have it.
    @ViewBuilder
    private func breakdownChoices(_ kinds: FileKinds, current: String) -> some View {
        ForEach(kinds.breakdowns) { breakdown in
            Text(breakdown.name).tag(breakdown.id)
        }
        if kinds.breakdown(id: current) == nil {
            Text(current == FileKindsFile.totalOnlyID ? SizeBreakdown.totalOnly.name : "\(current) (missing)").tag(current)
        }
    }
}

/// The row that gives a repository a breakdown of its own: the repository, typed or picked from
/// those the index knows, and the breakdown.
struct NewRepositorySizeBreakdownRow: View {
    let repositories: [String]
    let kinds: FileKinds
    let configuration: ConfigurationModel
    @State private var repository = ""
    @State private var breakdown = FileKindsFile.codeTestsDocsID

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                TextField("owner/name", text: $repository, prompt: Text("owner/name"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .onSubmit(add)
                if !repositories.isEmpty {
                    Menu {
                        ForEach(repositories.prefix(60), id: \.self) { name in
                            Button(name) { repository = name }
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
            .frame(maxWidth: .infinity)
            Picker(selection: $breakdown) {
                ForEach(kinds.breakdowns) { Text($0.name).tag($0.id) }
            } label: {
                Text("Size breakdown")
            }
            .labelsHidden()
            .fixedSize()
            Button("Add", action: add)
                .disabled(!canAdd)
        }
        .onAppear {
            if kinds.breakdown(id: breakdown) == nil, let first = kinds.breakdowns.first { breakdown = first.id }
        }
    }

    private var name: String { repository.trimmingCharacters(in: .whitespaces) }

    private var canAdd: Bool { Repository.isPlainName(name) && kinds.breakdown(id: breakdown) != nil }

    private func add() {
        guard canAdd else { return }
        configuration.chooseSizeBreakdown(breakdown, for: name)
        repository = ""
    }
}

/// One breakdown, read only: its name, then its kinds with their icons, in the order its lines
/// are drawn.
struct SizeBreakdownRow: View {
    let breakdown: SizeBreakdown
    let kinds: FileKinds

    var body: some View {
        LabeledContent {
            if breakdown.isTotalOnly {
                Text("The total alone").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    ForEach(breakdown.kinds, id: \.self) { id in
                        HStack(spacing: 4) {
                            if let kind = kinds.kind(id: id) {
                                PullRequestKindIcon(icon: kind.icon, name: kind.name)
                                Text(kind.name)
                            }
                        }
                    }
                }
                .foregroundStyle(.secondary)
            }
        } label: {
            Text(breakdown.name)
            Text(verbatim: breakdown.id).font(.caption.monospaced())
        }
    }
}

/// One kind of file, read only: its icon and name, what it is in words, and its path patterns.
struct FileKindRow: View {
    let kind: FileKind

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            PullRequestKindIcon(icon: kind.icon, name: kind.name)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(kind.name).fontWeight(.medium)
                    Text(verbatim: kind.id).font(.caption.monospaced()).foregroundStyle(.tertiary)
                }
                if let description = kind.description, !description.isEmpty {
                    Text(description)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if kind.paths.isEmpty {
                    Text("No paths: the files no other kind matches")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                ForEach(Array(kind.paths.enumerated()), id: \.offset) { _, pattern in
                    Text(verbatim: pattern)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textSelection(.enabled)
                        .help(pattern)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
