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
        ProcessInfo.processInfo.disableAutomaticTermination("Bose Bluetooth monitor")
        manager.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        manager.revealMenuBar()
        Task { await manager.refreshPairedDevices() }
        return false
    }
}

@main
struct BoseCtlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("hideWhenDisconnected") private var hideWhenDisconnected = true

    private var menuBarInserted: Binding<Bool> {
        Binding(
            get: { !hideWhenDisconnected || appDelegate.manager.shouldShowMenuBar },
            set: { inserted in
                if !inserted {
                    hideWhenDisconnected = true
                    appDelegate.manager.dismissManualReveal()
                }
            }
        )
    }

    var body: some Scene {
        MenuBarExtra(isInserted: menuBarInserted) {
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
