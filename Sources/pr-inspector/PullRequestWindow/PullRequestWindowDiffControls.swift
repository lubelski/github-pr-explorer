import PRInspectorCore
import SwiftUI

// The Changes toolbar (Figma row G.2): the Files toggle at its far left, a toggle for each kind of
// file that filters the diff, and Aa at its end, which opens the diff's settings in one larger
// popover. Then the note a file shows while whitespace is hidden. Each of the diff's settings
// writes `settings.json` (`DiffSettings`), so the command line tool and MCP change the same
// things. The layout, Two-up or Inline, and the filter are window state.

/// The bar under the lens bar, the scope of the open lens (G.2: "each band down the window
/// narrows the scope"). Every lens has it, so the panels and the lens's top stay where they are
/// when the lens changes (axiom 3, minimize jumpiness). The Files toggle is at its far left in
/// every lens, since the Files panel shows beside every lens. The kinds of file and Aa belong to
/// the Changes lens and show only there.
struct PullRequestWindowLensToolbar: View {
    let pullRequest: PullRequest
    let lens: PullRequestWindowLens
    let kinds: FileKinds
    @Binding var arrangement: PullRequestWindowArrangement
    @Binding var filter: PullRequestKindFilter
    @Binding var mode: DiffMode
    let settings: DiffSettings
    let change: ((inout DiffSettings) -> Void) -> Void

    static let height: CGFloat = 30

    var body: some View {
        HStack(spacing: 8) {
            filesToggle
            if lens == .changes {
                Divider().frame(height: 16)
                PullRequestWindowKindFilters(totals: PullRequestKindTotal.totals(pullRequest.files, kinds: kinds), filter: $filter)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                PullRequestWindowDiffOptionsButton(mode: $mode, settings: settings, change: change)
            } else {
                Spacer(minLength: 0)
            }
        }
        .controlSize(.small)
        .layoutProbe("window.lens-toolbar")
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background(Style.surface)
    }

    /// The same toggle as the header's sidebar toggle for Description, at the other end.
    private var filesToggle: some View {
        PullRequestWindowRegionToggle(panel: .files, symbol: "sidebar.left", arrangement: $arrangement)
    }
}

/// A toggle for each kind of file the pull request has, with its file count and its lines added
/// and removed, small and muted (G.2). The diff shows the kinds that are on. A right-click shows
/// one kind alone, or every kind again. Where the bar is short of room the lines go, then the row
/// scrolls.
struct PullRequestWindowKindFilters: View {
    let totals: [PullRequestKindTotal]
    @Binding var filter: PullRequestKindFilter

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(showsLines: true)
            row(showsLines: false)
            ScrollView(.horizontal, showsIndicators: false) { row(showsLines: false) }
        }
    }

    private func row(showsLines: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(totals) { total in
                PullRequestWindowKindToggle(total: total, isOn: filter.shows(total.kind), showsLines: showsLines) {
                    filter = filter.toggling(total.kind)
                }
                .contextMenu {
                    Button("Show Only \(total.kind.name)") { filter = filter.showingOnly(total.kind, of: totals) }
                    Button("Show Every Kind") { filter = .everything }
                        .disabled(!filter.hidesAny)
                }
            }
        }
        .fixedSize()
    }
}

/// One kind's toggle: "Code 3 +1348 −846". On, it is filled faintly; off, its words go lighter.
/// Its outline and size are the same either way, so nothing beside it moves.
struct PullRequestWindowKindToggle: View {
    let total: PullRequestKindTotal
    let isOn: Bool
    var showsLines = true
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 4) {
                Text(total.kind.name)
                    .foregroundStyle(isOn ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                Text(verbatim: "\(total.files)").foregroundStyle(.tertiary)
                if showsLines {
                    Text(verbatim: "+\(total.additions)")
                        .foregroundStyle(isOn ? AnyShapeStyle(Style.added.opacity(0.8)) : AnyShapeStyle(.quaternary))
                    Text(verbatim: "\u{2212}\(total.deletions)")
                        .foregroundStyle(isOn ? AnyShapeStyle(Style.removed.opacity(0.8)) : AnyShapeStyle(.quaternary))
                }
            }
            .font(.system(size: 11).monospacedDigit())
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 4).fill(isOn ? Color.primary.opacity(0.07) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Style.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(help)
        .accessibilityLabel(total.kind.name)
        .accessibilityValue(isOn ? "Shown" : "Hidden")
        .accessibilityAddTraits(.isToggle)
    }

    private var help: String {
        let files = total.files == 1 ? "1 \(total.kind.name.lowercased()) file" : "\(total.files) \(total.kind.name.lowercased()) files"
        let lines = "\(total.additions) lines added and \(total.deletions) removed"
        return isOn ? "\(files), \(lines). Click to hide them; right-click to show only them."
            : "\(files), \(lines), hidden. Click to show them."
    }
}

/// Aa at the toolbar's end, which opens the diff's settings.
struct PullRequestWindowDiffOptionsButton: View {
    @Binding var mode: DiffMode
    let settings: DiffSettings
    let change: ((inout DiffSettings) -> Void) -> Void
    @State private var showsOptions = false

    var body: some View {
        Button { showsOptions.toggle() } label: {
            HStack(spacing: 3) {
                Text(verbatim: "Aa").font(.system(size: 11.5, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 1)
        }
        .help("How the diff is drawn: its layout, what it shows, and the code\u{2019}s size and spacing")
        .accessibilityLabel("Diff options")
        .popover(isPresented: $showsOptions, arrowEdge: .bottom) {
            PullRequestWindowDiffOptions(mode: $mode, settings: settings, change: change)
        }
    }
}

/// Aa's popover, a carved-out space of Mac controls (G.2, and axiom 2): the layout, Two-up or
/// Inline; what the diff shows; and the code's size and line spacing. Each setting is written at
/// once, and every pull request window takes it. The layout is this window's own.
struct PullRequestWindowDiffOptions: View {
    @Binding var mode: DiffMode
    let settings: DiffSettings
    let change: ((inout DiffSettings) -> Void) -> Void

    static let width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Layout")
            Picker("Layout", selection: $mode) {
                Text("Two-up").tag(DiffMode.sideBySide)
                Text("Inline").tag(DiffMode.inline)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Show the old and new file side by side, or in one column. This window\u{2019}s own; a new window opens as the last was left.")

            heading("Show").padding(.top, 6)
            VStack(alignment: .leading, spacing: 7) {
                Toggle("Hide whitespace", isOn: binding(\.hidesWhitespace))
                    .help("Show lines that changed only in spaces and tabs as unchanged. Each file says how many changed lines that leaves.")
                Toggle("Line numbers", isOn: binding(\.showsLineNumbers))
                    .help("Show each line\u{2019}s old and new line numbers")
                Toggle("Mark changed words", isOn: binding(\.marksChangedWords))
                    .help("A line where a few words changed shows once, the removed words struck and the added ones marked. Off shows the old line above the new.")
                Toggle("Gray unchanged lines", isOn: binding(\.graysUnchangedLines))
                    .help("Draw unchanged lines gray, so the changed ones carry the color")
            }
            .toggleStyle(.checkbox)

            heading("Text").padding(.top, 6)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Size")
                    Text("\(settings.codeSize) pt").monospacedDigit().foregroundStyle(.secondary)
                    Slider(value: codeSize, in: Double(DiffSettings.codeSizeRange.lowerBound)...Double(DiffSettings.codeSizeRange.upperBound),
                           step: 1)
                        .labelsHidden()
                        .accessibilityLabel("Size")
                        .accessibilityValue("\(settings.codeSize) points")
                        .help("From \(DiffSettings.codeSizeRange.lowerBound) to \(DiffSettings.codeSizeRange.upperBound) points")
                }
                GridRow {
                    Text("Line spacing")
                    Text(settings.lineSpacing.title).foregroundStyle(.secondary)
                    Slider(value: lineSpacing, in: 0...Double(DiffLineSpacing.allCases.count - 1), step: 1)
                        .labelsHidden()
                        .accessibilityLabel("Line spacing")
                        .accessibilityValue(settings.lineSpacing.title)
                        .help(DiffLineSpacing.allCases.map(\.title).joined(separator: ", "))
                }
            }

            Divider().padding(.vertical, 4)
            Text("Layout is this window\u{2019}s own. The rest is for every pull request window, in settings.json under keys that start with diff.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12.5))
        .controlSize(.regular)
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
    }

    private func heading(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func binding(_ keyPath: WritableKeyPath<DiffSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: keyPath] }, set: { value in change { $0[keyPath: keyPath] = value } })
    }

    private var codeSize: Binding<Double> {
        Binding(get: { Double(settings.codeSize) }, set: { value in
            let size = Int(value.rounded())
            guard size != settings.codeSize else { return }
            change { $0.codeSize = size }
        })
    }

    private var lineSpacing: Binding<Double> {
        let all = DiffLineSpacing.allCases
        return Binding(get: { Double(all.firstIndex(of: settings.lineSpacing) ?? 0) }, set: { value in
            let spacing = all[min(max(Int(value.rounded()), 0), all.count - 1)]
            guard spacing != settings.lineSpacing else { return }
            change { $0.lineSpacing = spacing }
        })
    }
}

/// The line under a file's header while whitespace is hidden, when hiding it did something or
/// could not: how many changed lines are left, with a button that shows the file's whitespace
/// again; or that GitHub left the patch out or cut it short, so whitespace is hidden only in
/// what it sent, or nowhere (lean 6: what is hidden says so).
struct PullRequestWindowWhitespaceNote: View {
    enum Kind: Equatable {
        /// `shown` changed lines are left of `inPatch`.
        case folded(shown: Int, inPatch: Int)
        /// The person showed this file's whitespace again.
        case shownAgain
        /// GitHub sent no patch.
        case missingPatch
        /// GitHub's patch holds `inPatch` of the file's `inFile` changed lines. `shown` of them
        /// are left once whitespace is set aside.
        case cutShort(shown: Int, inPatch: Int, inFile: Int)
        /// GitHub's patch ends in the middle of a change, so it could not be read at all.
        case unreadable

        /// Nil when there is nothing to say: whitespace hidden changed nothing in the file, or
        /// the file has no lines, as a binary file has none.
        init?(document: DiffDocument, options: DiffLayout.Options, isShownAgain: Bool) {
            if isShownAgain { self = .shownAgain; return }
            if document.patchIsMissing { self = .missingPatch; return }
            if document.patchEndsInsideAHunk { self = .unreadable; return }
            guard let layout = document.layout(options) else { return nil }
            if document.patchIsCutShort {
                self = .cutShort(shown: layout.changedLinesShown, inPatch: layout.changedLinesInPatch,
                                 inFile: document.additions + document.deletions)
                return
            }
            guard layout.linesFoldedAsWhitespace > 0 else { return nil }
            self = .folded(shown: layout.changedLinesShown, inPatch: layout.changedLinesInPatch)
        }

        var text: String {
            switch self {
            case .folded(let shown, let inPatch):
                "Whitespace hidden: \(Self.lines(shown)) instead of \(inPatch)"
            case .shownAgain:
                "Whitespace shown in this file"
            case .missingPatch:
                "Whitespace not hidden: GitHub sent no patch for this file"
            case .cutShort(let shown, let inPatch, let inFile):
                shown == inPatch
                    ? "Whitespace hidden only in what GitHub sent: \(inPatch) of this file\u{2019}s \(inFile) changed lines"
                    : "Whitespace hidden only in what GitHub sent, \(inPatch) of \(inFile) changed lines: \(Self.lines(shown)) left"
            case .unreadable:
                "Whitespace not hidden: GitHub cut this file\u{2019}s patch short"
            }
        }

        var help: String {
            switch self {
            case .folded(let shown, let inPatch):
                "\(inPatch - shown) changed lines differ only in spaces and tabs, and show as unchanged, in their new form."
            case .shownAgain:
                "This file\u{2019}s whitespace shows again. Hide Whitespace is still on for the other files."
            case .missingPatch:
                "GitHub leaves the patch out for a very large file, so there are no lines to compare."
            case .cutShort:
                "GitHub cut this file\u{2019}s patch short. Only the lines it sent are shown and compared."
            case .unreadable:
                "The patch ends in the middle of a change, so its lines could not be read or compared."
            }
        }

        /// The button's title, or nil for none.
        var action: String? {
            switch self {
            case .folded: "Show Whitespace"
            case .cutShort(let shown, let inPatch, _): shown < inPatch ? "Show Whitespace" : nil
            case .shownAgain: "Hide Whitespace"
            case .missingPatch, .unreadable: nil
            }
        }

        var symbol: String {
            switch self {
            case .folded, .cutShort: "eye.slash"
            case .shownAgain: "eye"
            case .missingPatch, .unreadable: "exclamationmark.triangle"
            }
        }

        static func lines(_ count: Int) -> String { count == 1 ? "1 changed line" : "\(count) changed lines" }
    }

    let kind: Kind
    let toggle: () -> Void

    static let height: CGFloat = 26

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: kind.symbol)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            Text(kind.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(kind.help)
            if let action = kind.action {
                Button(action, action: toggle)
                    .buttonStyle(.link)
                    .foregroundStyle(Color.accentColor)
                    .help(kind == .shownAgain ? "Hide this file\u{2019}s whitespace again" : "Show this file\u{2019}s whitespace, with every changed line")
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.leading, DiffRowMetrics.railColumn + DiffRowMetrics.codeInset)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
        .background(Style.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(Style.hairline.opacity(0.6)).frame(height: 1) }
    }
}
