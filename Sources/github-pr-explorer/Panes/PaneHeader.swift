import GitHubPRExplorerCore
import SwiftUI

extension EnvironmentValues {
    /// True for a pane under another in the window's stack: it should not ask for focus.
    @Entry var paneIsCovered = false
}

/// A pane's header, under its title bar: the title and anything the pane puts at the trailing
/// end. There is no way back in it: a pane closes when its selection is released.
struct PaneHeader<Trailing: View>: View {
    let title: Text
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            title
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
    }
}
