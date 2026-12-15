import SwiftUI

@main
struct HealthDrinkTrackerApp: App {
    @StateObject private var store = TrackerStore()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
        }
    }
}
