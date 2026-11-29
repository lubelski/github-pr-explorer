import GitHubPRExplorerCore
import SwiftUI

/// The one window for a render, with the `paneStackWindow` experiment off unless the model's
/// configuration turned it on: flush columns, and the diff as a modal.
///
/// Most render states set up an `AppModel` the way the window with a row of tabs read it: a
/// saved filter chosen, a pull request or title row selected, the page's panes open. Here that
/// becomes the chain the one window opens it with, the way the window carries it over from
/// before (`WindowNavigation.opening`): the saved filter's favorite, All Pull Requests for
/// Everything, or Saved Filters and then the saved filter, with the selection in it.
@MainActor
enum WindowPreviews {
    /// A configuration for the renders that bring none of their own. Its Settings panes are
    /// never shown by them, so one is made for every such render.
    private static var shared: ConfigurationModel?

    private static var sharedConfiguration: ConfigurationModel {
        if let shared { return shared }
        let model = SettingsPreviews.model(SettingsPreviews.store())
        shared = model
        return model
    }

    /// The window over `app`. `navigation` replaces the chain the model's state opens, and
    /// `configure` can change anything else about the stack.
    static func window(_ app: AppModel, configuration: ConfigurationModel? = nil, updater: AppUpdater = .unavailable(),
                       listWidth: CGFloat? = nil, showsNavigationList: Bool = true, navigation: WindowNavigation? = nil,
                       configure: (PaneStackNavigator) -> Void = { _ in }) -> AnyView {
        let navigator = PaneStackNavigator(model: app)
        if let listWidth { navigator.setGeometry(WindowGeometry(widths: [.pullRequestList: listWidth])) }
        let chain = navigation ?? .opening(savedFilter: app.selectedFilterID, selection: app.listSelection, stars: app.stars)
        navigator.show(chain, showsNavigationList: showsNavigationList)
        configure(navigator)
        let settings = SettingsPaneContext(
            configuration: configuration ?? sharedConfiguration,
            context: SettingsContext(build: .preview, world: .standard, updater: updater, sync: SettingsPreviews.previewSync(),
                                     index: { [app] in app.index }, now: { [app] in app.now }))
        return AnyView(MainWindowView(model: app, navigator: navigator, updater: updater, settings: settings)
            .environment(\.hidesBotEventsInActivity, app.hidesBotEventsInActivity)
            .environment(\.historyNow, MockWorld.now))
    }

    /// The narrowest window with the navigation list, a list of pull requests at its standard
    /// width and the page at its least.
    static var smallest: CGSize {
        CGSize(width: WindowStackLayout.navigationWidth + WindowStackLayout.listWidth + FlushColumns.pageLeastWidth, height: 560)
    }

    /// The same without the navigation list.
    static var smallestWithoutNavigationList: CGSize {
        CGSize(width: WindowStackLayout.listWidth + FlushColumns.pageLeastWidth, height: 560)
    }
}
