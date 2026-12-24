import SwiftUI

/// Keep the phone tab hierarchy alive when unfolding changes the size class.
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        if UIDevice.current.userInterfaceIdiom == .pad && hSize == .regular {
            RootSplitView()
        } else {
            RootTabView()
        }
    }
}
