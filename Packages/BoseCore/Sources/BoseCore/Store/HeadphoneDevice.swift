import Foundation
import Observation

/// Granular `@Observable` state for one Bose headphone.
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

    public var isANCEnabled: Bool {
        switch model {
        case .qcUltra2: audioSettings.ancEnabled
        case .qc35: anrMode.isCancellingNoise
        }
    }

    public var statusSummary: String {
        switch phase {
        case .ready:
            switch model {
            case .qcUltra2:
                guard audioSettings.ancEnabled else { return "Noise Control Off" }
                let modeName = QCUltra2State.modeName(index: activeModeIndex, modes: modes, ancEnabled: true)
                if audioSettings.cncLevel == 0 || audioSettings.cncLevel == 10 {
                    return modeName
                }
                return "\(modeName) · \(audioSettings.quietLevel)/10"
            case .qc35:
                return anrMode == .off ? "Noise Control Off" : "ANC \(anrMode.displayName)"
            }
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
        switch record.capabilities {
        case .qcUltra2(let s):
            activeModeIndex = s.activeModeIndex
            modes = s.modes
            audioSettings = s.audioSettings
            eq = s.eq
            multipoint = s.multipoint
            autoPause = s.autoPause
        case .qc35(let s):
            anrMode = s.anr
        }
    }

    public func matches(profile: UserProfile) -> Bool {
        guard profile.matches(device: identity) else { return false }
        switch model {
        case .qcUltra2:
            if let eq = profile.eq, self.eq != eq { return false }
            if let cnc = profile.cncLevel, audioSettings.cncLevel != cnc { return false }
            if let anc = profile.ancEnabled, audioSettings.ancEnabled != anc { return false }
            if let wind = profile.windBlock, audioSettings.windBlock != wind { return false }
            if let spatial = profile.spatial, audioSettings.spatial != spatial { return false }
            return true
        case .qc35:
            return profile.anr == nil || anrMode == profile.anr
        }
    }
}
