import AppKit
import Foundation

@MainActor
public final class PowerMonitor {
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var onWillSleep: (() -> Void)?
    private var onDidWake: (() -> Void)?

    public init() {}

    public func start(
        onWillSleep: @escaping () -> Void,
        onDidWake: @escaping () -> Void
    ) {
        stop()
        self.onWillSleep = onWillSleep
        self.onDidWake = onDidWake

        let wsCenter = NSWorkspace.shared.notificationCenter
        sleepObserver = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onWillSleep?()
            }
        }
        wakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onDidWake?()
            }
        }
    }

    public func stop() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        if let sleepObserver { wsCenter.removeObserver(sleepObserver) }
        if let wakeObserver { wsCenter.removeObserver(wakeObserver) }
        sleepObserver = nil
        wakeObserver = nil
    }
}
