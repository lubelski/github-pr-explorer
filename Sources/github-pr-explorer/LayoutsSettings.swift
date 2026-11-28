import AppKit
import GitHubPRExplorerCore
import SwiftUI

/// Settings, Layouts, after Figma row 17 ("a list of names"): a plain vertical list of every
/// layout by name, each with its shape, a Default mark, and a small drawing at the trailing
/// edge. No layout is special: the actions under the list apply to the selected row, whichever
/// it is. Restore Default Layouts adds back the layouts that ship with the app. Files that
/// failed are listed above.
struct LayoutsSettingsView: View {
    let configuration: ConfigurationModel
    @State private var selection: String?
    @State private var renaming: LayoutEntry?
    @State private var newName = ""
    @State private var deleting: LayoutEntry?
    @State private var restoring: DefaultLayoutsRestore?
    @Environment(\.editLayoutOnPage) private var editLayoutOnPage
    @Environment(\.openWindow) private var openWindow

    init(configuration: ConfigurationModel, selection: String? = nil) {
        self.configuration = configuration
        _selection = State(initialValue: selection)
    }

    /// Opens Settings on this section, as Manage Layouts… under the cog does.
    @MainActor
    static func open(_ openSettings: () -> Void) {
        UserDefaults.standard.set(SettingsSection.layouts.rawValue, forKey: SettingsRootView.selectedSectionKey)
        openSettings()
    }

    private var layouts: [LayoutEntry] { configuration.snapshot.layouts }
    private var selected: LayoutEntry? { layouts.first { $0.id == selection } }
    private var defaultID: String { configuration.snapshot.settings.defaultLayout }

    var body: some View {
        let problems = configuration.snapshot.problems.filter {
            $0.file.hasPrefix(ConfigurationStore.layoutsFolderName + "/") || $0.file.hasPrefix("built in")
        }
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Layouts")
                    .font(.system(size: 20, weight: .semibold))
                Text("A layout is a named arrangement of blocks.")
                    .foregroundStyle(.secondary)
            }
            ForEach(problems, id: \.self) { problem in
                ProblemRow(problem: problem, configuration: configuration)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.1)))
            }
            List(selection: $selection) {
                ForEach(layouts) { entry in
                    LayoutRow(entry: entry, isDefault: entry.id == defaultID)
                        .tag(entry.id)
                        .contextMenu { actions(for: entry) }
                }
            }
            .listStyle(.bordered)
            .alternatingRowBackgrounds(.disabled)
            .frame(minHeight: 200)
            .overlay {
                if layouts.isEmpty {
                    Text("No layouts. Pages use a copy of Decision first kept in the app. Restore Default Layouts\u{2026} adds the defaults back.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.top, 60)
                        .padding(.horizontal, 40)
                }
            }
            // Its own row, so the row under it keeps its width at the window's narrowest.
            HStack(spacing: 8) {
                Button("Edit on a Pull Request\u{2026}") { if let selected { editOnPage(selected) } }
                    .help("Edit the selected layout by moving its blocks on a pull request's page, in the main window")
                Spacer()
            }
            .disabled(selected == nil)
            HStack(spacing: 8) {
                Button("Rename\u{2026}") { if let selected { rename(selected) } }
                Button("Duplicate") { if let selected { configuration.duplicate(selected.id) } }
                Button("Set as Default") { if let selected { configuration.setDefaultLayout(selected.id) } }
                    .disabled(selected?.id == defaultID)
                Button("Delete\u{2026}") { deleting = selected }
                Button("Show in Finder") { configuration.showInFinder(selected?.file) }
                Spacer()
            }
            .disabled(selected == nil)
            HStack {
                Button("Restore Default Layouts\u{2026}") { restoring = configuration.defaultLayoutsRestorePlan }
                Spacer()
            }
            FileFootnote(text: "Each layout is a file in layouts/ in the configuration folder, which you, a coding agent, `github-pr-explorer-ctl layouts` and MCP can change too. The app picks up a change as soon as it is saved.")
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert("Rename Layout", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let renaming { configuration.renameLayout(renaming.id, to: newName) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog(deleting.map { "Delete \u{201C}\($0.layout.name)\u{201D}?" } ?? "",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let deleting { configuration.deleteLayout(deleting.id) }
                deleting = nil
                selection = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text(deleteMessage)
        }
        .confirmationDialog("Restore the default layouts?",
                            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } })) {
            if restoring?.changesNothing == false {
                Button("Restore") {
                    configuration.restoreDefaultLayouts()
                    restoring = nil
                }
            }
            Button(restoring?.changesNothing == true ? "OK" : "Cancel", role: .cancel) { restoring = nil }
        } message: {
            Text(restoreMessage)
        }
    }

    @ViewBuilder private func actions(for entry: LayoutEntry) -> some View {
        Button("Edit on a Pull Request\u{2026}") { editOnPage(entry) }
        Divider()
        Button("Rename\u{2026}") { rename(entry) }
        Button("Duplicate") { configuration.duplicate(entry.id) }
        Button("Set as Default") { configuration.setDefaultLayout(entry.id) }
            .disabled(entry.id == defaultID)
        Button("Delete\u{2026}") { deleting = entry }
        Divider()
        Button("Show in Finder") { configuration.showInFinder(entry.file) }
    }

    /// Brings the main window forward in Edit Layout on this layout. There is no editor in
    /// Settings: a layout is judged by how a real pull request looks in it.
    private func editOnPage(_ entry: LayoutEntry) {
        editLayoutOnPage?(entry.id)
        openWindow(id: "main")
        NSApplication.shared.activate()
    }

    private func rename(_ entry: LayoutEntry) {
        newName = entry.layout.name
        renaming = entry
    }

    private var deleteMessage: String {
        guard let deleting else { return "" }
        var text = "History keeps it, and can bring it back."
        if deleting.id == defaultID {
            if let next = layouts.first(where: { $0.id != deleting.id }) {
                text += " It is the default layout, so \(next.layout.name) becomes the default."
            } else {
                text += " It is the last layout, so pages use a copy of Decision first kept in the app."
            }
        }
        return text
    }

    private var restoreMessage: String {
        guard let restoring else { return "" }
        if restoring.changesNothing { return "The default layouts are all here and unchanged, so there is nothing to restore." }
        var lines = restoring.lines
        if restoring.newDefaultLayout != nil {
            lines.append("The default layout setting follows the changed layout, so pages look as they do now.")
        }
        lines.append("Nothing is overwritten, and the restore is one version in History.")
        return lines.joined(separator: "\n")
    }
}

/// A row: the name, with "1 tab, 7 blocks" under it, a Default mark, and a small drawing of the
/// layout at the trailing edge, secondary to the name.
struct LayoutRow: View {
    let entry: LayoutEntry
    let isDefault: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.layout.name)
                    .fontWeight(.medium)
                Text(entry.shape)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if isDefault {
                Tag(text: "Default", color: .secondary)
            }
            LayoutThumbnail(layout: entry.layout, compact: true)
                .frame(width: 40, height: 26)
                .opacity(0.8)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

/// A small drawing of a layout: its tabs across the top when it has more than one, and the
/// first tab's columns at their widths, each block a grey rectangle, a small block shorter
/// than a large one. Compact, the blocks share the column's height, so a long column still
/// fits in a drawing the size of a row's icon.
struct LayoutThumbnail: View {
    let layout: PageLayout
    var compact = false

    var body: some View {
        let tab = layout.tabs.first
        let spacing: CGFloat = compact ? 1.5 : 3
        VStack(alignment: .leading, spacing: compact ? 2 : 4) {
            if layout.tabs.count > 1 {
                HStack(spacing: compact ? 1.5 : 3) {
                    ForEach(Array(layout.tabs.enumerated()), id: \.offset) { index, _ in
                        Capsule()
                            .fill(index == 0 ? Color.accentColor.opacity(0.8) : Color.secondary.opacity(0.35))
                            .frame(width: compact ? 5 : 14, height: compact ? 2 : 4)
                    }
                }
            }
            GeometryReader { proxy in
                let columns = tab?.columns ?? []
                let total = columns.reduce(0) { $0 + $1.width }
                let available = max(0, proxy.size.width - spacing * CGFloat(max(0, columns.count - 1)))
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                        let weights = column.blocks.reduce(CGFloat(0)) { $0 + ($1.size == .large ? 2 : 1) }
                        let height = max(0, proxy.size.height - spacing * CGFloat(max(0, column.blocks.count - 1)))
                        VStack(spacing: spacing) {
                            ForEach(Array(column.blocks.enumerated()), id: \.offset) { _, block in
                                let weight: CGFloat = block.size == .large ? 2 : 1
                                RoundedRectangle(cornerRadius: compact ? 0.75 : 1.5)
                                    .fill(Color.secondary.opacity(0.45))
                                    .frame(height: compact ? (weights > 0 ? height * weight / weights : 0) : weight * 5)
                            }
                        }
                        .frame(width: total > 0 ? available * column.width / total : 0, alignment: .top)
                    }
                }
            }
            .clipped()
        }
        .padding(compact ? 3 : 6)
        .background(RoundedRectangle(cornerRadius: compact ? 3 : 5).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: compact ? 3 : 5).strokeBorder(Style.hairline))
        .accessibilityLabel("A drawing of the layout \(layout.name)")
    }
}
