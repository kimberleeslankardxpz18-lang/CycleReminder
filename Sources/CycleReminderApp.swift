import SwiftUI

@main
struct CycleReminderApp: App {
    @StateObject private var store = ReminderStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onAppear {
                    store.requestNotificationPermission()
                    store.refreshCyclesForCurrentDate()
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                store.refreshCyclesForCurrentDate()
            }
        }
    }
}

