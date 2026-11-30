import SwiftUI

/// The button that hides and shows the navigation list, in the title bar just after the window
/// buttons. The View menu has the same, with Control-Command-S.
struct NavigationListButton: View {
    @Bindable var navigator: PaneStackNavigator

    var body: some View {
        Button {
            navigator.toggleNavigationList()
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 13))
                .frame(width: 24, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(navigator.showsNavigationList ? "Hide the navigation list (Control-Command-S)" : "Show the navigation list (Control-Command-S)")
        .accessibilityLabel(NavigationListButton.title(showing: navigator.showsNavigationList))
    }

    /// The View menu's item and the button's name.
    static func title(showing: Bool) -> String { showing ? "Hide Navigation List" : "Show Navigation List" }
}
