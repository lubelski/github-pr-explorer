import PRInspectorCore
import SwiftUI

/// Render states for the pull request window, drawn offscreen from the mock
/// world: a small pull request, an ordinary one in both modes, a very large one (many files, a
/// long description with images), its tests shown alone and some kinds of file hidden by the
/// Changes toolbar, and the window at a narrow, laptop-like width. Then the worked example at the
/// window's least, default and greatest widths, through each tab, with the sidebar hidden, with
/// Changes moved into the sidebar and Description into the main area, with the list of files
/// shown, and with a tab being dragged into the sidebar (Figma row G.4).
///
/// Clicks, keys, hovering and scrolling cannot be drawn offscreen.
@MainActor
enum PullRequestWindowPreviews {
    static let size = CGSize(width: 1440, height: 900)
    static let narrow = CGSize(width: 1024, height: 700)

    static func states() -> [SettingsPreviews.State] {
        let world = MockWorld.standard
        let pullRequests = world.pullRequests
        let example = pullRequests.first { $0.reference == MockWorld.workedExample }
        let small = pullRequests.first { $0.state == .open && $0.files.count == 1 && !$0.body.isEmpty && $0.files[0].patch != nil }
        let manyFiles = pullRequests.first { $0.files.count >= 100 }
        let withTests = pullRequests.first { pullRequest in
            PullRequestFileFolder.group(pullRequest.files).contains { $0.kinds.count >= 2 && $0.kinds.contains { $0.id == "tests" } }
        }

        var states: [SettingsPreviews.State] = []
        func add(_ name: String, _ pullRequest: PullRequest?, size: CGSize = size, mode: DiffMode = .sideBySide,
                 kindsHidden: Set<String> = [], onlyTests: Bool = false, arrangement: PullRequestWindowArrangement = .firstChoice,
                 diff: DiffSettings = .standard, world: MockWorld = .standard, showsDiffOptions: Bool = false,
                 folds: PullRequestWindowFolds = PullRequestWindowFolds(), tabDrag: PullRequestWindowTabDrag? = nil,
                 images: [String: DescriptionImage] = [:]) {
            guard let pullRequest else {
                FileHandle.standardError.write(Data("No mock pull request for \(name)\n".utf8))
                return
            }
            states.append(SettingsPreviews.State(name: name, size: size) {
                window(pullRequest, mode: mode, kindsHidden: kindsHidden, onlyTests: onlyTests, world: world, arrangement: arrangement, diff: diff,
                       showsDiffOptions: showsDiffOptions, folds: folds, tabDrag: tabDrag, images: images)
            })
        }
        add("pull-request-window-small", small)
        add("pull-request-window-ordinary", example)
        add("pull-request-window-ordinary-inline", example, mode: .inline)
        add("pull-request-window-large", manyFiles.map { large($0, in: pullRequests) })
        add("pull-request-window-tests-only", withTests, onlyTests: true)
        // The Changes toolbar with Tests and Docs off: the toggles go light, a line above the
        // folders says what they hide, and each folder says how many of its files are hidden.
        add("pull-request-window-kinds-hidden", example, kindsHidden: ["tests", "docs"])
        add("pull-request-window-narrow", example, size: narrow)
        add("pull-request-window-large-narrow", manyFiles.map { large($0, in: pullRequests) }, size: narrow, mode: .inline)
        let first = PullRequestWindowArrangement.firstChoice
        for lens in PullRequestWindowLens.allCases where lens != .changes && lens != .description {
            add("pull-request-window-\(lens.rawValue)-lens", example, arrangement: first.choosing(lens))
        }
        // The main area and the sidebar (Figma row G.4): the first window at its three widths,
        // the sidebar hidden, Changes moved into the sidebar with Description in the main area,
        // the list of files shown, the sidebar dragged wider, and a tab being dragged.
        for width in MockWindowWidth.allCases {
            add("pull-request-window-areas-\(width.rawValue)", example, size: HardCasePreviews.pullRequestWindowSize(width))
        }
        add("pull-request-window-sidebar-hidden", example, arrangement: first.showingSidebar(false))
        let swapped = first.moving(.changes, to: .sidebar)?.moving(.description, to: .main, at: 0)
        add("pull-request-window-changes-in-sidebar", example, arrangement: swapped ?? first)
        add("pull-request-window-changes-in-sidebar-least", example, size: HardCasePreviews.pullRequestWindowSize(.least),
            arrangement: swapped ?? first)
        add("pull-request-window-files-shown", example, arrangement: first.showingFiles(true))
        add("pull-request-window-files-shown-least", example, size: HardCasePreviews.pullRequestWindowSize(.least),
            arrangement: first.showingFiles(true))
        add("pull-request-window-sidebar-wide", example, arrangement: first.withSidebarWidth(720))
        // Images in the description: drawn, in the main area and in the sidebar, and then
        // still loading or failed, where each draws as its alt text.
        let pictured = example.map(withImages)
        let swappedImages = first.moving(.changes, to: .sidebar)?.moving(.description, to: .main, at: 0) ?? first
        add("pull-request-window-description-images", pictured, arrangement: swappedImages, images: imageStates(loaded: true))
        add("pull-request-window-description-images-sidebar", pictured, images: imageStates(loaded: true))
        add("pull-request-window-description-images-least", pictured, size: HardCasePreviews.pullRequestWindowSize(.least),
            arrangement: swappedImages, images: imageStates(loaded: true))
        add("pull-request-window-description-images-loading", pictured, arrangement: swappedImages, images: imageStates(loaded: false))
        // The preview a click on an image opens: loaded, failed with the steps its fetch took,
        // and in a mode where nothing fetches images.
        let upload = MarkdownImage(alt: "The reports table, before", url: "https://github.com/user-attachments/assets/00000000-0000-4000-8000-000000000001", width: 1440)
        let build = BuildInfo(version: "0.46.0", build: "106", commit: "abc1234")
        func preview(_ name: String, _ state: DescriptionImage?, steps: [String], source: String) {
            states.append(SettingsPreviews.State(name: name, size: DescriptionImagePreview.idealSize) {
                AnyView(DescriptionImagePreview(image: upload, state: state, steps: steps, sourceName: source, build: build))
            })
        }
        preview("description-image-preview-loaded", MockDescriptionImages.placeholder(for: upload),
                steps: ["Asked for by the description at 9:41:02 AM, from GitHub.", "Found on disk: 1440 × 810 pixels, 184 KB."], source: "GitHub")
        preview("description-image-preview-failed", .failed("GitHub answered 404."), steps: [
            "Asked for by the description at 9:41:02 AM, from GitHub.",
            "Asked GitHub for the description as HTML (bodyHTML), try 1 of 2.",
            "The HTML has 2 images, on private-user-images.githubusercontent.com.",
            "Matched by its asset ID to an address on private-user-images.githubusercontent.com.",
            "The download answered 404, which usually means the signed address had expired. Asking for the HTML again.",
            "Asked GitHub for the description as HTML (bodyHTML), try 2 of 2.",
            "The HTML has 2 images, on private-user-images.githubusercontent.com.",
            "Matched by its asset ID to an address on private-user-images.githubusercontent.com.",
            "The download failed: GitHub answered 404.",
        ], source: "GitHub")
        preview("description-image-preview-not-fetched", nil, steps: [], source: "None")
        add("pull-request-window-everything-in-sidebar", example,
            arrangement: [PullRequestWindowLens.checks, .conversation, .commits].reduce(first) { $0.moving($1, to: .sidebar) ?? $0 })
        // Checks being dragged into the sidebar, after Description, as G.4 draws it: the ghost
        // under the pointer and a caret where it would land. Then the main area's last tab held
        // over the sidebar, where it may not go: a faint ghost and no caret.
        let sidebarX = size.width - PullRequestWindowAreaWidths.sidebarFirstWidth(for: size.width)
        add("pull-request-window-tab-dragging", example,
            tabDrag: PullRequestWindowTabDrag(lens: .checks, location: CGPoint(x: sidebarX + 150, y: 20),
                                              target: .init(area: .sidebar, position: 1)))
        let alone = [PullRequestWindowLens.checks, .conversation, .commits].reduce(first) { $0.moving($1, to: .sidebar) ?? $0 }
        add("pull-request-window-tab-dragging-refused", example, arrangement: alone,
            tabDrag: PullRequestWindowTabDrag(lens: .changes, location: CGPoint(x: sidebarX + 200, y: 20), target: nil))

        // The diff's basic helpers (Figma rows F.14, F.16 to F.18), on the hard set's list
        // wrapped in a function and on a pull request made for them, `diffHelpers`. Description
        // is hidden, so the diff has the room.
        let wrapped = MockWorld.hardCases.index.pullRequest(MockHardCase.listWrappedInFunction.reference)
        let roomy = first.showingSidebar(false)
        add("pull-request-window-whitespace-shown", wrapped, mode: .inline, arrangement: roomy, world: .hardCases)
        add("pull-request-window-whitespace-hidden", wrapped, mode: .inline, arrangement: roomy,
            diff: DiffSettings(hidesWhitespace: true), world: .hardCases)
        add("pull-request-window-whitespace-hidden-two-up", wrapped, arrangement: roomy,
            diff: DiffSettings(hidesWhitespace: true), world: .hardCases)
        let helpers = example.map(diffHelpers)
        add("pull-request-window-diff-helpers", helpers, mode: .inline, arrangement: roomy)
        add("pull-request-window-diff-helpers-two-up", helpers, arrangement: roomy)
        add("pull-request-window-diff-helpers-whitespace-hidden", helpers, mode: .inline, arrangement: roomy,
            diff: DiffSettings(hidesWhitespace: true))
        add("pull-request-window-diff-helpers-old-above-new", helpers, mode: .inline, arrangement: roomy,
            diff: DiffSettings(marksChangedWords: false))
        add("pull-request-window-diff-helpers-full-color", helpers, mode: .inline, arrangement: roomy,
            diff: DiffSettings(graysUnchangedLines: false))
        add("pull-request-window-diff-helpers-line-numbers", helpers, mode: .inline, arrangement: roomy,
            diff: DiffSettings(showsLineNumbers: true))
        add("pull-request-window-diff-helpers-line-numbers-two-up", helpers, arrangement: roomy,
            diff: DiffSettings(showsLineNumbers: true))
        // Whitespace hidden over patches GitHub cut short or left out: each file says so.
        let patches = helpers.map { pullRequest in
            var some = pullRequest
            some.files = pullRequest.files.filter { $0.path.hasSuffix("limits.ts") || $0.path.hasPrefix("billing/reports/") }
            return some
        }
        add("pull-request-window-whitespace-hidden-patches", patches, mode: .inline, arrangement: roomy,
            diff: DiffSettings(hidesWhitespace: true))
        // How small code can go, and the other end: 9 points compact, 14 points roomy.
        add("pull-request-window-code-smallest", helpers, mode: .inline, arrangement: roomy,
            diff: DiffSettings(codeSize: DiffSettings.codeSizeRange.lowerBound, lineSpacing: .compact))
        add("pull-request-window-code-10", helpers, mode: .inline, arrangement: roomy, diff: DiffSettings(codeSize: 10))
        add("pull-request-window-code-14-roomy", helpers, mode: .inline, arrangement: roomy,
            diff: DiffSettings(codeSize: 14, lineSpacing: .roomy))
        // The diff's cards (Figma row G.2): files at the top level with no bar, a file at the top
        // level and one in a folder folded, and a folder folded. Then the same with Other off in
        // the toolbar, so a folder's bar says both what is folded and what the filter hides.
        let cards = helpers.map(withTopLevelFiles)
        let folded = PullRequestWindowFolds(files: ["package.json", "billing/reports/large-fixture.json"],
                                            folders: ["billing/invoices/"])
        add("pull-request-window-cards", cards, mode: .inline, arrangement: roomy)
        add("pull-request-window-cards-folded", cards, mode: .inline, arrangement: roomy, folds: folded)
        add("pull-request-window-cards-folded-two-up", cards, arrangement: roomy, folds: folded)
        add("pull-request-window-cards-folded-filtered", cards.map(withMixedFolder), mode: .inline, kindsHidden: ["tests"],
            arrangement: roomy, folds: PullRequestWindowFolds(folders: ["billing/invoices/"]))
        // Syntax by lightness (Figma row G.3) on a file with every kind of line, unchanged lines
        // gray and not.
        let mixed = helpers.map { pullRequest in
            var some = pullRequest
            some.files = pullRequest.files.filter { $0.path.hasSuffix("totals.ts") || $0.path.hasSuffix("limits.ts") }
            return some
        }
        add("pull-request-window-syntax-mixed", mixed, mode: .inline, arrangement: roomy)
        add("pull-request-window-syntax-mixed-full-color", mixed, mode: .inline, arrangement: roomy,
            diff: DiffSettings(graysUnchangedLines: false))
        add("pull-request-window-syntax-mixed-two-up", mixed, arrangement: roomy)
        // Aa's popover open under its button.
        add("pull-request-window-diff-options", helpers, mode: .inline, arrangement: roomy, showsDiffOptions: true)
        return states
    }

    /// A pull request made for the diff's helpers, for renders only: the worked example's header
    /// with files that show each one. A few words changed in a line; a line with more changes
    /// than read well on one line, which shows old above new; a block removed whole and one
    /// added whole; a block only indented; and two files whose patches GitHub cut short or left
    /// out. Placeholder code, in the mock world's own style.
    static func diffHelpers(_ example: PullRequest) -> PullRequest {
        var pullRequest = example
        func file(_ path: String, _ hunks: [PatchWriter.Hunk], additions: Int? = nil, deletions: Int? = nil) -> ChangedFile {
            let lines = hunks.flatMap(\.lines)
            return ChangedFile(path: path, changeKind: .modified, additions: additions ?? lines.count { $0.hasPrefix("+") },
                               deletions: deletions ?? lines.count { $0.hasPrefix("-") }, patch: PatchWriter.write(hunks))
        }
        pullRequest.files = [
            file("billing/invoices/totals.ts", [
                PatchWriter.Hunk(oldStart: 1, lines: [
                    " import { Money } from \"../money\";",
                    "-import { roundCents } from \"./rounding\";",
                    "+import { roundToCents } from \"./rounding\";",
                    " import type { Invoice, LineItem } from \"./types\";",
                ]),
                PatchWriter.Hunk(oldStart: 12, section: "export function invoiceTotal(invoice: Invoice): Money {", lines: [
                    " export function invoiceTotal(invoice: Invoice): Money {",
                    "-  const subtotal = sum(invoice.items);",
                    "+  const subtotal = sum(invoice.items, invoice.currency);",
                    "   const tax = taxFor(subtotal, invoice.region);",
                    "-  return roundCents(subtotal + tax);",
                    "+  return roundToCents(subtotal.plus(tax), invoice.currency);",
                    " }",
                    " ",
                    "-// Discounts are applied before tax, as finance asked in March.",
                    "-export const discountOrder = \"beforeTax\";",
                    "+export function discountOrder(region: Region): DiscountOrder {",
                    "+  return region.taxIncluded ? \"afterTax\" : \"beforeTax\";",
                    "+}",
                    " ",
                    " function sum(items: LineItem[]): Money {",
                    "-  return items.reduce((total, item) => total + item.amount, 0);",
                    "+  return items.reduce((total, line) => total.plus(line.amount), Money.zero(currency));",
                    " }",
                ]),
            ]),
            file("billing/invoices/limits.ts", [
                PatchWriter.Hunk(oldStart: 4, lines: [
                    " ",
                    "-export const limits = {",
                    "-  lineItems: 500,",
                    "-  attachments: 20,",
                    "-  notesLength: 2000,",
                    "-};",
                    "+export function limitsFor(plan: Plan) {",
                    "+  return {",
                    "+    lineItems: plan.isEnterprise ? 5000 : 500,",
                    "+    attachments: 20,",
                    "+    notesLength: 2000,",
                    "+  };",
                    "+}",
                    " ",
                ]),
            ]),
            file("billing/invoices/legacy-export.ts", [
                PatchWriter.Hunk(oldStart: 30, section: "export class InvoiceExport {", lines: [
                    "   }",
                    " ",
                    "-  // The CSV export from before the reports page. Nothing calls it.",
                    "-  toLegacyCSV(invoice: Invoice): string {",
                    "-    return invoice.items.map((item) => [item.sku, item.amount].join(\",\")).join(\"\\n\");",
                    "-  }",
                    " }",
                ]),
            ]),
            file("billing/reports/large-fixture.json", [
                PatchWriter.Hunk(oldStart: 1, lines: [
                    " {",
                    "-  \"generatedAt\": \"2026-10-01\",",
                    "+  \"generatedAt\": \"2026-11-01\",",
                    "   \"accounts\": [",
                ]),
            ], additions: 812, deletions: 790),
            ChangedFile(path: "billing/reports/snapshot.json", changeKind: .modified, additions: 4_210, deletions: 3_988, patch: nil),
        ]
        pullRequest.additions = pullRequest.files.reduce(0) { $0 + $1.additions }
        pullRequest.deletions = pullRequest.files.reduce(0) { $0 + $1.deletions }
        pullRequest.reviewThreads = []
        return pullRequest
    }

    /// The diff helpers' pull request with two files at the top level, which have no folder bar.
    static func withTopLevelFiles(_ helpers: PullRequest) -> PullRequest {
        var pullRequest = helpers
        pullRequest.files.insert(contentsOf: [
            patchedFile("package.json", oldStart: 6, [
                "   \"scripts\": {",
                "     \"build\": \"tsc -p .\",",
                "-    \"test\": \"vitest run\"",
                "+    \"test\": \"vitest run\",",
                "+    \"test:billing\": \"vitest run billing\"",
                "   },",
            ]),
            patchedFile("tsconfig.json", oldStart: 2, [
                "   \"compilerOptions\": {",
                "-    \"target\": \"es2020\",",
                "+    \"target\": \"es2022\",",
                "     \"strict\": true,",
            ]),
        ], at: 0)
        return totalled(pullRequest)
    }

    /// A pull request with a test beside the code in `billing/invoices/`, so that folder has a
    /// kind the toolbar can hide.
    static func withMixedFolder(_ pullRequest: PullRequest) -> PullRequest {
        var some = pullRequest
        some.files.append(patchedFile("billing/invoices/totals.test.ts", oldStart: 1, [
            " import { invoiceTotal } from \"./totals\";",
            "+import { Money } from \"../money\";",
        ]))
        return totalled(some)
    }

    private static func patchedFile(_ path: String, oldStart: Int, _ lines: [String]) -> ChangedFile {
        ChangedFile(path: path, changeKind: .modified, additions: lines.count { $0.hasPrefix("+") },
                    deletions: lines.count { $0.hasPrefix("-") },
                    patch: PatchWriter.write([PatchWriter.Hunk(oldStart: oldStart, lines: lines)]))
    }

    private static func totalled(_ pullRequest: PullRequest) -> PullRequest {
        var some = pullRequest
        some.additions = some.files.reduce(0) { $0 + $1.additions }
        some.deletions = some.files.reduce(0) { $0 + $1.deletions }
        return some
    }

    /// The window for a render, with every diff built before it is drawn, over the standard mock
    /// world unless another is given.
    static func window(_ pullRequest: PullRequest, mode: DiffMode, kindsHidden: Set<String> = [], onlyTests: Bool = false,
                       world: MockWorld = .standard,
                       arrangement: PullRequestWindowArrangement = .firstChoice, diff: DiffSettings = .standard,
                       showsDiffOptions: Bool = false, folds: PullRequestWindowFolds = PullRequestWindowFolds(),
                       tabDrag: PullRequestWindowTabDrag? = nil, images: [String: DescriptionImage] = [:]) -> AnyView {
        let model = AppModel(index: world.index, now: world.now, build: .preview)
        for (key, image) in images { model.descriptionImages.set(image, for: key) }
        model.diffSettings = diff
        let diffs = PullRequestWindowDiffs()
        diffs.buildNow(pullRequest)
        var filter = PullRequestKindFilter(hiding: kindsHidden)
        if onlyTests, let tests = model.fileKinds.kind(id: "tests") {
            filter = filter.showingOnly(tests, of: PullRequestKindTotal.totals(pullRequest.files, kinds: model.fileKinds))
        }
        let window = PullRequestWindowView(model: model, pullRequest: pullRequest, diffs: diffs, mode: mode,
                                           arrangement: arrangement, kindFilter: filter, folds: folds, tabDrag: tabDrag)
        guard showsDiffOptions else { return AnyView(window) }
        // Aa's popover, drawn where it opens under its button at the Changes toolbar's end.
        return AnyView(ZStack(alignment: .topTrailing) {
            window
            PullRequestWindowDiffOptions(mode: .constant(mode), settings: diff) { _ in }
                .modifier(PopoverChrome())
                .offset(x: -diffOptionsTrailing, y: diffOptionsTop)
        })
    }

    /// Where Aa's popover is drawn: its trailing edge from the window's, and its top.
    static let diffOptionsTrailing: CGFloat = 10
    static let diffOptionsTop: CGFloat = 152

    /// The pull request given a description of images: an upload as GitHub writes it, a
    /// before-and-after pair, a very tall one, a very wide one, one still loading and one that
    /// failed. For renders only, as `large` is.
    static func withImages(_ pullRequest: PullRequest) -> PullRequest {
        var pictured = pullRequest
        pictured.body = """
            ## Before and after
            The header now stays put while the table scrolls.

            <img width="1440" alt="The reports table, before" src="https://github.com/user-attachments/assets/00000000-0000-4000-8000-000000000001">
            ![The reports table, after](https://assets.acme.example/pull-requests/reports-after.png)

            ### The whole settings page
            <img width="400" height="1600" alt="The settings page, top to bottom" src="https://assets.acme.example/pull-requests/settings-tall.png">

            ### A year of the timeline
            <img width="2400" height="300" alt="The timeline across a year" src="https://assets.acme.example/pull-requests/timeline-wide.png">

            ![The export dialog](https://assets.acme.example/pull-requests/export-dialog.png)
            ![The empty state](https://assets.acme.example/pull-requests/empty-state.png)

            The totals row is a follow-up.
            """
        return pictured
    }

    /// The images of `withImages`: drawn placeholders when `loaded`, except one still loading
    /// and one that failed, and every one loading otherwise.
    static func imageStates(loaded: Bool) -> [String: DescriptionImage] {
        let document = MarkdownDocument(markdown: withImages(MockWorld.standard.pullRequests[0]).body)
        var states: [String: DescriptionImage] = [:]
        for image in document.images {
            if !loaded {
                states[image.key] = .pending
            } else if image.url.hasSuffix("export-dialog.png") {
                states[image.key] = .pending
            } else if image.url.hasSuffix("empty-state.png") {
                states[image.key] = .failed("GitHub answered 404, twice.")
            } else {
                states[image.key] = MockDescriptionImages.placeholder(for: image)
            }
        }
        return states
    }

    /// The pull request with the most files, given a long description: the mock world's longest
    /// bodies one after another, images and all. The mock world has no one pull request with
    /// both, and adding one would change what the other renders and the tests draw from, so it is
    /// put together here, for renders only.
    static func large(_ pullRequest: PullRequest, in all: [PullRequest]) -> PullRequest {
        var large = pullRequest
        let longest = all.filter { $0.id != pullRequest.id }.sorted { $0.body.count > $1.body.count }.prefix(4)
        large.body = longest.map(\.body).joined(separator: "\n\n---\n\n")
        return large
    }
}
