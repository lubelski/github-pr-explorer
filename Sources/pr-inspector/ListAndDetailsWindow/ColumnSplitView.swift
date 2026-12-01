import AppKit
import SwiftUI

/// The main window's two columns in the system's split view, `NSSplitViewController`: the
/// navigation list and the list of pull requests. The edge between them is the system's
/// divider, so it drags, keeps within each column's least and most width, and is remembered
/// between launches under `autosaveName`. Hiding the navigation list collapses its column, as
/// the system's sidebars do. The list takes the rest of the window.
///
/// AppKit, because SwiftUI's split views each fight the window's own title bar
/// (`StandardTitleBar`): `NavigationSplitView` puts in a toolbar with its own sidebar button and
/// runs the sidebar up under the title bar, and `HSplitView` does not remember its widths.
struct ColumnSplitView: NSViewControllerRepresentable {
    var showsNavigationList: Bool
    /// Where the widths are remembered, in the app's defaults. Nil in renders, so every render
    /// starts from the same widths.
    var autosaveName: String?
    var navigation: AnyView
    var list: AnyView
    /// Told when the navigation list's column collapses or comes back by a drag of its edge.
    var navigationListCollapsed: (Bool) -> Void

    /// The navigation list's widths: where it starts, its least, and its most; and the least
    /// the list is given. The list's table scrolls sideways when its columns need more.
    enum Widths {
        static let navigation: (start: CGFloat, least: CGFloat, most: CGFloat) = (200, 160, 360)
        static let listLeast: CGFloat = 700
    }

    func makeNSViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.navigationListCollapsed = navigationListCollapsed
        controller.update(self, environment: context.environment, animated: false)
        if let autosaveName { controller.splitView.autosaveName = autosaveName }
        return controller
    }

    func updateNSViewController(_ controller: Controller, context: Context) {
        controller.navigationListCollapsed = navigationListCollapsed
        controller.update(self, environment: context.environment, animated: !context.transaction.disablesAnimations)
    }

    final class Controller: NSSplitViewController {
        private let navigationHost = Controller.host()
        private let listHost = Controller.host()
        private lazy var navigationItem = NSSplitViewItem(viewController: navigationHost)
        private lazy var listItem = NSSplitViewItem(viewController: listHost)
        var navigationListCollapsed: ((Bool) -> Void)?
        private var reportedCollapse: Bool?

        /// A hosting controller that leaves its size to the split view.
        private static func host() -> NSHostingController<AnyView> {
            let host = NSHostingController(rootView: AnyView(EmptyView()))
            host.sizingOptions = []
            return host
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            splitView.isVertical = true
            splitView.dividerStyle = .thin
            navigationItem.canCollapse = true
            navigationItem.minimumThickness = Widths.navigation.least
            navigationItem.maximumThickness = Widths.navigation.most
            navigationItem.holdingPriority = .init(rawValue: 260)
            listItem.minimumThickness = Widths.listLeast
            listItem.holdingPriority = .defaultLow
            addSplitViewItem(navigationItem)
            addSplitViewItem(listItem)
        }

        private var placedStartingWidths = false

        /// The navigation list's starting width, the first time the columns are laid out,
        /// unless the split view remembered one of its own.
        override func viewDidLayout() {
            super.viewDidLayout()
            guard !placedStartingWidths, splitView.bounds.width > 0 else { return }
            placedStartingWidths = true
            if let name = splitView.autosaveName, !name.isEmpty,
               UserDefaults.standard.object(forKey: "NSSplitView Subview Frames \(name)") != nil { return }
            if !navigationItem.isCollapsed {
                splitView.setPosition(Widths.navigation.start, ofDividerAt: 0)
            }
        }

        /// The columns' views take the window's environment, which a hosting controller of its
        /// own does not pass down by itself.
        func update(_ columns: ColumnSplitView, environment: EnvironmentValues, animated: Bool) {
            _ = view
            navigationHost.rootView = AnyView(columns.navigation.environment(\.self, environment))
            listHost.rootView = AnyView(columns.list.environment(\.self, environment))
            let collapsed = !columns.showsNavigationList
            if navigationItem.isCollapsed != collapsed {
                reportedCollapse = collapsed
                if animated && view.window != nil {
                    navigationItem.animator().isCollapsed = collapsed
                } else {
                    navigationItem.isCollapsed = collapsed
                }
            }
        }

        override func splitViewDidResizeSubviews(_ notification: Notification) {
            super.splitViewDidResizeSubviews(notification)
            let collapsed = navigationItem.isCollapsed
            guard reportedCollapse != collapsed else { return }
            reportedCollapse = collapsed
            navigationListCollapsed?(collapsed)
        }
    }
}
