import BoseCore
import ServiceManagement
import SwiftData
import SwiftUI

private enum PopoverRoute {
    case bluetoothDenied
    case empty
    case device(HeadphoneDevice)
}

struct ControlPopoverView: View {
    let manager: BoseManager
    @Query(sort: \SavedDevice.lastConnectedAt, order: .reverse) private var savedDevices: [SavedDevice]

    private var route: PopoverRoute {
        if let device = manager.activeDevice {
            return .device(device)
        }
        return manager.isBluetoothAccessDenied ? .bluetoothDenied : .empty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch route {
            case .device(let device):
                DeviceHeader(manager: manager, device: device, savedDevices: savedDevices)
                DeviceDeckView(manager: manager, device: device)
            case .bluetoothDenied:
                EmptyStateCard(
                    symbolName: "hand.raised.fill",
                    title: "Bluetooth Access Needed",
                    subtitle: "Allow Bluetooth access in System Settings to connect.",
                    actionTitle: "Open Settings"
                ) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                        NSWorkspace.shared.open(url)
                    }
                }
            case .empty:
                EmptyStateCard(
                    symbolName: "headphones",
                    title: "No Headphones Connected",
                    subtitle: "Turn on your paired Bose device and refresh.",
                    actionTitle: "Refresh",
                    onHideIcon: manager.dismissManualReveal
                ) {
                    Task { await manager.refreshPairedDevices() }
                }
            }

            if let error = manager.lastError {
                ErrorBanner(message: error, onDismiss: manager.clearError)
            }
        }
        .padding(12)
        .frame(width: 312)
    }
}

private struct DeviceDeckView: View {
    let manager: BoseManager
    let device: HeadphoneDevice

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch device.phase {
            case .ready:
                ForEach(device.capabilities.sections) { section in
                    ControlSectionView(section: section, device: device, manager: manager)
                }
            case .connecting:
                Card(title: "Status") {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Connecting to \(device.name)…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            case .disconnected, .failed:
                Card(title: "Status") {
                    HStack {
                        Text("Ready to connect")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Connect") {
                            Task { await manager.connect(identity: device.identity) }
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)
                    }
                }
            }
        }
    }
}

private struct ControlSectionView: View {
    let section: ControlSection
    let device: HeadphoneDevice
    let manager: BoseManager

    var body: some View {
        VStack(spacing: 0) {
            switch section {
            case .profiles:
                ProfilesSectionView(device: device, manager: manager)
            case .continuousNoiseControl:
                NoiseControlCard(
                    settings: device.audioSettings,
                    accessories: device.capabilities.noiseAccessories
                ) {
                    manager.setAudioSettings($0, deviceID: device.id)
                }
            case .steppedNoiseControl:
                SteppedNoiseControlCard(mode: device.anrMode) { mode in
                    Task { await manager.setANR(mode, deviceID: device.id) }
                }
            case .equalizer:
                EqualizerCard(eq: device.eq) {
                    manager.setEQ($0, deviceID: device.id)
                }
            }
        }
    }
}

private struct DeviceHeader: View {
    let manager: BoseManager
    let device: HeadphoneDevice
    let savedDevices: [SavedDevice]

    var body: some View {
        HStack(spacing: 10) {
            GlassSymbolBadge(symbolName: device.symbolName)

            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(device.statusSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if let battery = device.batteryPercent {
                BatteryBadge(percent: battery, isLive: device.phase.isReady)
            } else if device.phase.isConnecting {
                ProgressView()
                    .controlSize(.small)
            }

            OptionsMenu(manager: manager, device: device, savedDevices: savedDevices)
        }
    }
}

private struct EllipsisMenu<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            content
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

private struct OptionsMenu: View {
    let manager: BoseManager
    let device: HeadphoneDevice
    let savedDevices: [SavedDevice]
    @AppStorage("showBatteryInMenuBar") private var showBatteryInMenuBar = false
    @AppStorage("hideWhenDisconnected") private var hideWhenDisconnected = true

    var body: some View {
        EllipsisMenu {
            if savedDevices.count > 1 {
                Section("Devices") {
                    ForEach(savedDevices, id: \.mac) { item in
                        Button {
                            manager.selectDevice(mac: item.mac)
                        } label: {
                            if item.mac == device.id {
                                Label(item.name, systemImage: "checkmark")
                            } else {
                                Text(item.name)
                            }
                        }
                    }
                }
            }

            if !device.activeSettingToggles.isEmpty {
                Section("Headphones") {
                    ForEach(device.activeSettingToggles) { toggle in
                        Toggle(toggle.title, isOn: Binding(
                            get: { device.toggleValue(toggle) },
                            set: { value in
                                Task { await manager.setSettingToggle(toggle, enabled: value, deviceID: device.id) }
                            }
                        ))
                    }
                }
            }

            Section("App") {
                Toggle("Hide When Disconnected", isOn: $hideWhenDisconnected)
                Toggle("Show Battery in Menu Bar", isOn: $showBatteryInMenuBar)
                Toggle("Launch at Login", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { enabled in
                        if enabled {
                            try? SMAppService.mainApp.register()
                        } else {
                            try? SMAppService.mainApp.unregister()
                        }
                    }
                ))
                Button("Reconnect") {
                    Task { await manager.connect(identity: device.identity) }
                }
                if hideWhenDisconnected && !manager.hasActiveConnection {
                    Button("Hide Icon Now") {
                        manager.dismissManualReveal()
                    }
                }
            }

            Divider()

            Button("Quit") {
                Task {
                    await manager.stop()
                    NSApp.terminate(nil)
                }
            }
            .keyboardShortcut("q")
        }
    }
}

private struct BatteryBadge: View {
    let percent: Int
    let isLive: Bool

    var body: some View {
        Label("\(percent)%", systemImage: symbol)
            .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(isLive ? tint : .secondary)
    }

    private var symbol: String {
        switch percent {
        case ..<16: "battery.0percent"
        case ..<36: "battery.25percent"
        case ..<66: "battery.50percent"
        case ..<86: "battery.75percent"
        default: "battery.100percent"
        }
    }

    private var tint: Color {
        if percent <= 20 { return .red }
        if percent <= 35 { return .orange }
        return .primary
    }
}

private struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct GlassSymbolBadge: View {
    let symbolName: String

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: 16, weight: .medium))
            .frame(width: 32, height: 32)
            .glassEffect(.regular, in: Circle())
    }
}

private struct EmptyStateCard: View {
    let symbolName: String
    let title: String
    let subtitle: String
    let actionTitle: String
    var onHideIcon: (() -> Void)? = nil
    let action: () -> Void
    @AppStorage("hideWhenDisconnected") private var hideWhenDisconnected = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                GlassSymbolBadge(symbolName: symbolName)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                EllipsisMenu {
                    Toggle("Hide When Disconnected", isOn: $hideWhenDisconnected)
                    if hideWhenDisconnected, let onHideIcon {
                        Button("Hide Icon Now", action: onHideIcon)
                    }
                    Divider()
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }
            HStack {
                Spacer()
                Button(actionTitle, action: action)
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.quaternary.opacity(0.5))
        }
    }
}
