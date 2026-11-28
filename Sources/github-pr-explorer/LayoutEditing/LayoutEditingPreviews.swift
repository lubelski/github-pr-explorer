import GitHubPRExplorerCore
import SwiftUI

/// Edit Layout's render states, for `--render-previews`. The drag gestures themselves cannot be
/// drawn offscreen, so a drag is drawn as the page shows it while one is under way: the block
/// lifted and the line where it would land.
extension PreviewRenderer {
    /// A layout that puts the header somewhere other than the top: the description first, the
    /// title and status small at the top of the narrow column, and the actions at its foot.
    static let headerElsewhere = PageLayout(id: "header-elsewhere", name: "Description first", tabs: [
        LayoutTab(name: "Pull request", columns: [
            LayoutColumn(width: 1.85, blocks: [
                BlockPlacement(.description), BlockPlacement(.threads), BlockPlacement(.files),
            ]),
            LayoutColumn(width: 1, blocks: [
                BlockPlacement(.titleAndStatus, .small), BlockPlacement(.checks, .small), BlockPlacement(.reviewers),
                BlockPlacement(.actions),
            ]),
        ]),
    ])

    static func layoutEditingStates() -> [State] {
        let world = MockWorld.standard
        let example = MockWorld.workedExample
        let library = LayoutLibrary(files: LayoutLibrary.builtInFiles()
            + [("header-elsewhere.json", (try? headerElsewhere.encoded()) ?? Data())])
        func model(layout: String = LayoutLibrary.fallbackID, tab: Int = 0) -> AppModel {
            let model = AppModel(index: world.index, now: world.now, library: library, selection: example, build: .preview)
            model.layoutID = layout
            model.selectedTab = tab
            return model
        }
        func editing(layout: String = LayoutLibrary.fallbackID, tab: Int = 0,
                     _ change: (AppModel) -> Void = { _ in }) -> AppModel {
            let model = model(layout: layout, tab: tab)
            model.beginEditingLayout()
            change(model)
            return model
        }
        return [
            // Edit This Layout… on Decision first: the header still fixed above, as two
            // halves, every block outlined, and the tray with what is not on the page.
            State(name: "layout-edit-decision-first") { editing() },
            // Unsaved changes: Files moved to the top of the right column, Checks made small,
            // Owners touched taken off the page, and a column edge dragged.
            State(name: "layout-edit-unsaved") {
                editing { model in
                    model.editLayout { editor in
                        editor.drop(.block(BlockLocation(tab: 0, column: 0, index: 2)),
                                    on: .slot(BlockSlot(tab: 0, column: 1, index: 0)))
                        editor.setSize(.small, of: .placed(BlockLocation(tab: 0, column: 1, index: 1)))
                        editor.remove(.placed(BlockLocation(tab: 0, column: 1, index: 3)))
                        editor.draft.resizeColumns(inTab: 0, edge: 0, leadingShare: 0.58)
                    }
                }
            },
            // Tabbed, on its Files tab: the strip of tabs to drag, rename and remove, and + Tab.
            State(name: "layout-edit-tabbed") { editing(layout: "tabbed", tab: 1) },
            // A block mid-drag: Threads lifted from the left column, landing between Checks and
            // Reviewers. The system's drag image is not drawn offscreen.
            State(name: "layout-edit-dragging") {
                editing { model in
                    model.layoutEditing?.drag = .block(BlockLocation(tab: 0, column: 0, index: 1))
                    model.layoutEditing?.dropTarget = .slot(BlockSlot(tab: 0, column: 1, index: 1))
                }
            },
            // A block dragged onto a tab's title, which lights up.
            State(name: "layout-edit-dragging-onto-tab") {
                editing(layout: "tabbed", tab: 0) { model in
                    model.layoutEditing?.drag = .block(BlockLocation(tab: 0, column: 0, index: 1))
                    model.layoutEditing?.dropTarget = .tab(3)
                }
            },
            // The header as two blocks: half of it moved into the page, so both are placed.
            State(name: "layout-edit-header-placed") {
                editing { model in
                    model.editLayout { $0.drop(.fixedHeader(.actions), on: .slot(BlockSlot(tab: 0, column: 1, index: 4))) }
                }
            },
            // New Layout…: a copy under a new name, not saved yet.
            State(name: "layout-edit-new") {
                let model = model()
                model.beginNewLayout()
                return model
            },
            // The file changed on disk while it was edited: the edit is kept, and the bar says so.
            State(name: "layout-edit-changed-on-disk") {
                editing { model in
                    model.editLayout { $0.draft.setSize(.small, at: BlockLocation(tab: 0, column: 1, index: 0)) }
                    var changed = model.library.layout(id: LayoutLibrary.fallbackID)
                    changed.tabs[0].columns[0].width = 2.5
                    model.library = LayoutLibrary(files: [("decision-first.json", (try? changed.encoded()) ?? Data()),
                                                          LayoutLibrary.builtInFiles()[1]])
                    model.noticeLayoutOnDisk()
                }
            },
            // A layout that places the header blocks away from the top, out of edit mode.
            State(name: "layout-header-elsewhere") { model(layout: "header-elsewhere") },
            // The same with a diff open: the header is in the blocks, so the pane covers it.
            State(name: "layout-header-elsewhere-diff") {
                let model = model(layout: "header-elsewhere")
                if let pr = model.selectedPullRequest {
                    model.openFile("auth/middleware.ts")
                    model.buildDocumentNow(for: pr, path: "auth/middleware.ts")
                }
                return model
            },
            // Saved through a configuration folder made for the render: one version, and the page
            // shows the saved layout, out of edit mode.
            State(name: "layout-edit-saved") {
                let store = SettingsPreviews.store()
                let configuration = SettingsPreviews.model(store)
                let app = AppModel(index: world.index, now: world.now, library: configuration.snapshot.library,
                                   selection: example, build: .preview)
                app.apply(configuration.snapshot, previous: nil)
                app.layoutWriter = configuration
                configuration.onApply = { [weak app] snapshot, previous in app?.apply(snapshot, previous: previous) }
                app.beginEditingLayout()
                app.editLayout { editor in
                    editor.drop(.fixedHeader(.titleAndStatus), on: .slot(BlockSlot(tab: 0, column: 0, index: 1)))
                    editor.draft.addTab(named: "Files")
                }
                if let files = app.layoutEditing?.editor.draft.location(of: .files) {
                    app.editLayout { $0.drop(.block(files), on: .tab(1)) }
                }
                let saved = app.saveLayoutEdit()
                print("layout-edit-saved: saved \(saved), versions \((try? store.versions().count) ?? -1), latest \((try? store.versions().first?.summary) ?? "none")")
                return app
            },
        ]
    }
}
