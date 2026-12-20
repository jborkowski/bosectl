import BoseCore
import ServiceManagement
import SwiftUI

struct ControlPopoverView: View {
    let manager: BoseManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let device = manager.activeDevice {
                DeviceHeader(manager: manager, device: device)

                if device.phase.isReady {
                    DeviceControlsSection(manager: manager, device: device)
                } else if !device.phase.isConnecting {
                    HStack {
                        Spacer()
                        Button("Connect") {
                            Task { await manager.connect(identity: device.identity) }
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)
                    }
                }
            } else {
                EmptyStateRow(
                    isBluetoothAccessDenied: manager.isBluetoothAccessDenied,
                    onRefresh: { Task { await manager.refreshPairedDevices() } }
                )
            }

            if let error = manager.lastError {
                ErrorBanner(message: error, onDismiss: manager.clearError)
            }
        }
        .padding(12)
        .frame(width: 312)
    }
}

private struct DeviceHeader: View {
    let manager: BoseManager
    let device: HeadphoneDevice

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "headphones")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 32, height: 32)
                .glassEffect(.regular, in: Circle())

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

            OptionsMenu(manager: manager, device: device)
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

    var body: some View {
        EllipsisMenu {
            if manager.devices.count > 1 {
                Section("Headphones") {
                    ForEach(manager.devices) { item in
                        Button {
                            manager.selectedDeviceID = item.id
                            if !item.phase.isReady && !item.phase.isConnecting {
                                Task { await manager.connect(identity: item.identity) }
                            }
                        } label: {
                            if item.id == device.id {
                                Label(item.name, systemImage: "checkmark")
                            } else {
                                Text(item.name)
                            }
                        }
                    }
                }
            }

            if device.phase.isReady && device.model == .qcUltra2 {
                Section("Headphones") {
                    Toggle("Multipoint", isOn: Binding(
                        get: { device.multipoint },
                        set: { value in Task { await manager.setMultipoint(value, deviceID: device.id) } }
                    ))
                    Toggle("Auto Play/Pause", isOn: Binding(
                        get: { device.autoPause },
                        set: { value in Task { await manager.setAutoPause(value, deviceID: device.id) } }
                    ))
                }
            }

            Section("App") {
                Toggle("Show Battery in Menu Bar", isOn: Binding(
                    get: { manager.showBatteryInMenuBar },
                    set: { manager.showBatteryInMenuBar = $0 }
                ))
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

private struct DeviceControlsSection: View {
    let manager: BoseManager
    let device: HeadphoneDevice
    @State private var renaming: UserProfile?
    @State private var newName = ""

    var body: some View {
        ProfileChips(
            device: device,
            profiles: manager.profiles(for: device.model),
            onApply: { profile in Task { await manager.applyProfile(profile) } },
            onSaveCurrent: { profile in
                guard let saved = manager.saveCurrentSettings(as: profile), profile == nil else { return }
                newName = saved.name
                renaming = saved
            },
            onRename: { profile in
                newName = profile.name
                renaming = profile
            },
            onDelete: { manager.deleteProfile(id: $0.id) }
        )
        .alert("Rename Profile", item: $renaming) { profile in
            TextField("Name", text: $newName)
            Button("Rename") {
                var renamed = profile
                let trimmed = newName.trimmingCharacters(in: .whitespaces)
                renamed.name = trimmed.isEmpty ? profile.name : trimmed
                manager.saveProfile(renamed)
            }
            Button("Cancel", role: .cancel) {}
        }

        switch device.model {
        case .qcUltra2:
            NoiseControlCard(settings: device.audioSettings) {
                manager.setAudioSettings($0, deviceID: device.id)
            }
            EqualizerCard(eq: device.eq) {
                manager.setEQ($0, deviceID: device.id)
            }
        case .qc35:
            QC35NoiseCard(mode: device.anrMode) { mode in
                Task { await manager.setANR(mode, deviceID: device.id) }
            }
        }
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

private struct EmptyStateRow: View {
    let isBluetoothAccessDenied: Bool
    let onRefresh: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(isBluetoothAccessDenied ? "Bluetooth access needed" : "No headphones connected")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            if isBluetoothAccessDenied {
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                Button("Refresh", action: onRefresh)
            }
            EllipsisMenu {
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }
}
