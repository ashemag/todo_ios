import SwiftUI

@main
struct GoalsApp: App {
    @StateObject private var store = GoalsStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            GoalsView()
                .environmentObject(store)
                .tint(.primary)
                .task { await store.load() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background: store.didEnterBackground()
                    case .active: store.didBecomeActive()
                    default: break
                    }
                }
        }
    }
}
