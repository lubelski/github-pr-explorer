import PRInspectorCore
import SwiftUI

// The Changes lens's controls for its diff's helpers and the size of its code (Figma row F.14),
// and the note a file shows while whitespace is hidden. Each control writes a setting in
// `settings.json` (`DiffSettings`), so the command line tool and MCP change the same things.

/// Hide Whitespace and Line Numbers, each a button that stays pressed while it is on, then Aa,
/// which opens the code's size and spacing and the other two helpers.
///
/// Where the lens bar is short of room, `compact` draws the two buttons as symbols, with their
/// names in their tooltips.
struct PullRequestWindowDiffHelpers: View {
    let settings: DiffSettings
    let change: ((inout DiffSettings) -> Void) -> Void
    var compact = false
    @State private var showsOptions = false

    var body: some View {
        HStack(spacing: 6) {
            Toggle(isOn: binding(\.hidesWhitespace)) {
                if compact { Image(systemName: "text.word.spacing") } else { Text("Hide Whitespace") }
            }
            .toggleStyle(.button)
            .help("Hide Whitespace: show lines that changed only in spaces and tabs as unchanged. Each file says how many changed lines that leaves.")
            .accessibilityLabel("Hide Whitespace")
            Toggle(isOn: binding(\.showsLineNumbers)) {
                if compact { Image(systemName: "list.number") } else { Text("Line Numbers") }
            }
            .toggleStyle(.button)
            .help("Line Numbers: show each line\u{2019}s old and new line numbers")
            .accessibilityLabel("Line Numbers")
            Button { showsOptions.toggle() } label: {
                Text(verbatim: "Aa")
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 1)
            }
            .help("The code\u{2019}s size and line spacing, and how changed and unchanged lines are drawn")
            .accessibilityLabel("Diff text and helpers")
            .popover(isPresented: $showsOptions, arrowEdge: .bottom) {
                PullRequestWindowDiffOptions(settings: settings, change: change)
            }
        }
        .fixedSize()
    }

    private func binding(_ keyPath: WritableKeyPath<DiffSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: keyPath] }, set: { value in change { $0[keyPath: keyPath] = value } })
    }
}

/// Aa's popover: the code's size and line spacing, and the two helpers that change only how
/// lines are drawn. Each change is written at once, and every pull request window takes it.
struct PullRequestWindowDiffOptions: View {
    let settings: DiffSettings
    let change: ((inout DiffSettings) -> Void) -> Void

    static let width: CGFloat = 400

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Code size:").gridColumnAlignment(.trailing)
                    Stepper(value: Binding(get: { settings.codeSize }, set: { size in change { $0.codeSize = size } }),
                            in: DiffSettings.codeSizeRange) {
                        Text("\(settings.codeSize) pt").monospacedDigit()
                    }
                    .help("From \(DiffSettings.codeSizeRange.lowerBound) to \(DiffSettings.codeSizeRange.upperBound) points")
                }
                GridRow {
                    Text("Line spacing:")
                    Picker("Line spacing", selection: Binding(get: { settings.lineSpacing },
                                                              set: { spacing in change { $0.lineSpacing = spacing } })) {
                        ForEach(DiffLineSpacing.allCases, id: \.self) { spacing in
                            Text(spacing.title).tag(spacing)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                GridRow {
                    Text("Lines:")
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Mark changed words inside one line", isOn: Binding(
                            get: { settings.marksChangedWords }, set: { on in change { $0.marksChangedWords = on } }))
                            .help("A line where a few words changed shows once, the removed words struck and the added ones marked. Off shows the old line above the new.")
                        Toggle("Gray unchanged lines", isOn: Binding(
                            get: { settings.graysUnchangedLines }, set: { on in change { $0.graysUnchangedLines = on } }))
                            .help("Draw unchanged lines gray, so the changed ones carry the color")
                    }
                    .toggleStyle(.checkbox)
                }
            }
            Text("For every pull request window. Also in settings.json, under keys that start with diff.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12.5))
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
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
