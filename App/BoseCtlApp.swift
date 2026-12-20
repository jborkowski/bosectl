import AppIntents
import BoseCore
import SwiftData
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let manager = BoseManager()

    override init() {
        super.init()
        let manager = manager
        AppDependencyManager.shared.add(dependency: manager)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        manager.start()
    }
}

@main
struct BoseCtlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            ControlPopoverView(manager: appDelegate.manager)
                .modelContainer(appDelegate.manager.modelContainer)
        } label: {
            MenuBarLabel(manager: appDelegate.manager)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabel: View {
    let manager: BoseManager
    @AppStorage("showBatteryInMenuBar") private var showBatteryInMenuBar = false

    var body: some View {
        let symbol = manager.activeDevice?.symbolName ?? "headphones"
        if showBatteryInMenuBar,
           let device = manager.activeDevice,
           device.phase.isReady,
           let battery = device.batteryPercent {
            Label("\(battery)%", systemImage: symbol)
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: symbol)
        }
    }
}
