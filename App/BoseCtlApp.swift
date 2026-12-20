import AppIntents
import BoseCore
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
        } label: {
            MenuBarLabel(manager: appDelegate.manager)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabel: View {
    let manager: BoseManager

    var body: some View {
        if manager.showBatteryInMenuBar,
           let device = manager.activeDevice,
           device.phase.isReady,
           let battery = device.batteryPercent {
            Label("\(battery)%", systemImage: "headphones")
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "headphones")
        }
    }
}
