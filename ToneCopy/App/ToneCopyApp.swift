import SwiftUI

@main
struct ToneCopyApp: App {
    @StateObject private var store = RecipeStore()

    var body: some Scene {
        WindowGroup {
            ExploreView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(AppTheme.accent)
        }
    }
}
