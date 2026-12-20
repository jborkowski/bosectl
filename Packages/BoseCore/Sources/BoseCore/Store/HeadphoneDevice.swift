import Foundation
import Observation

/// Granular `@Observable` state for one Bose device.
/// Flat `Equatable` stored properties keep SwiftUI invalidation scoped to the exact control that changed.
@MainActor
@Observable
public final class HeadphoneDevice: Identifiable {
    public let identity: DeviceIdentity
    public var name: String
    public var firmware: String?
    public var phase: ConnectionPhase = .disconnected
    public var batteryPercent: Int?
    public var activeModeIndex: Int?
    public var modes: [HardwareModeSlot] = []
    public var audioSettings = AudioSettingsState()
    public var eq: EQSettings = .flat
    public var multipoint = true
    public var autoPause = true
    public var anrMode: ANRMode = .high

    public nonisolated var id: String { identity.id }
    public var model: DeviceModel { identity.model }
    public var capabilities: DeviceCapabilities { identity.capabilities }
    public var symbolName: String { identity.symbolName }

    public var activeSettingToggles: [DeviceSettingToggle] {
        phase.isReady ? capabilities.settingToggles : []
    }

    public func toggleValue(_ toggle: DeviceSettingToggle) -> Bool {
        switch toggle {
        case .multipoint: multipoint
        case .autoPause: autoPause
        }
    }

    public var isANCEnabled: Bool {
        if capabilities.cnc { return audioSettings.ancEnabled }
        if capabilities.anr { return anrMode.isCancellingNoise }
        return false
    }

    public var statusSummary: String {
        switch phase {
        case .ready:
            if capabilities.cnc {
                guard audioSettings.ancEnabled else { return "Noise Control Off" }
                let modeName = HardwareModeSlot.modeName(index: activeModeIndex, modes: modes, ancEnabled: true)
                if audioSettings.cncLevel == 0 || audioSettings.cncLevel == 10 {
                    return modeName
                }
                return "\(modeName) · \(audioSettings.quietLevel)/10"
            }
            if capabilities.anr {
                return anrMode == .off ? "Noise Control Off" : "ANC \(anrMode.displayName)"
            }
            return "Connected"
        case .connecting:
            return "Connecting…"
        case .disconnected, .failed:
            return "Not connected"
        }
    }

    public init(identity: DeviceIdentity) {
        self.identity = identity
        self.name = identity.bluetoothName
        self.firmware = identity.firmware
    }

    public func apply(_ record: DeviceRecord) {
        name = record.identity.bluetoothName
        firmware = record.identity.firmware
        phase = record.phase
        batteryPercent = record.batteryPercent
        if capabilities.modes {
            activeModeIndex = record.activeModeIndex
            modes = record.modes
        }
        if capabilities.cnc { audioSettings = record.audioSettings }
        if capabilities.eq { eq = record.eq }
        if capabilities.multipoint { multipoint = record.multipoint }
        if capabilities.autoPause { autoPause = record.autoPause }
        if capabilities.anr { anrMode = record.anrMode }
    }

    public func matches(profile: SavedProfile) -> Bool {
        guard profile.matches(device: identity) else { return false }
        if capabilities.eq && eq != profile.eq { return false }
        if capabilities.cnc {
            if audioSettings.cncLevel != profile.cncLevel { return false }
            if audioSettings.ancEnabled != profile.ancEnabled { return false }
            if capabilities.windBlock && audioSettings.windBlock != profile.windBlock { return false }
            if capabilities.spatial && audioSettings.spatial != profile.spatial { return false }
        }
        return true
    }
}
