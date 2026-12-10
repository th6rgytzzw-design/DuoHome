import SwiftUI
import UIKit

@main
struct DuoHomeApp: App {
    @StateObject private var store = LibraryStore()
    @StateObject private var controller = ControllerInput()

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(controller)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .onOpenURL { _ in
                    // duohome:// just brings the launcher to the front (handy for Shortcuts automations).
                }
        }
    }
}
