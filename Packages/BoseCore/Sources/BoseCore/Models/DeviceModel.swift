import CBmapCore
import Foundation

public enum ControlSection: String, Identifiable, Equatable, Sendable {
    case profiles
    case continuousNoiseControl
    case steppedNoiseControl
    case equalizer

    public var id: String { rawValue }
}

public enum NoiseAccessory: String, Identifiable, Equatable, Sendable {
    case spatial
    case windBlock

    public var id: String { rawValue }
}

public enum DeviceSettingToggle: String, Identifiable, Equatable, Sendable {
    case multipoint
    case autoPause

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .multipoint: "Multipoint"
        case .autoPause: "Auto Play/Pause"
        }
    }
}

/// Feature availability derived directly from a device's static C17 BMAP spec.
public struct DeviceCapabilities: Equatable, Sendable {
    public let profiles: Bool
    public let modes: Bool
    public let cnc: Bool
    public let anr: Bool
    public let spatial: Bool
    public let windBlock: Bool
    public let eq: Bool
    public let multipoint: Bool
    public let autoPause: Bool
    public let sections: [ControlSection]
    public let noiseAccessories: [NoiseAccessory]
    public let settingToggles: [DeviceSettingToggle]

    public var noiseControl: Bool { cnc || anr }

    public init(spec: bmap_device_spec_t) {
        let profiles = spec.mode_config.supported && spec.editable_slot_last > 0
        let modes = spec.get_all_modes.supported && spec.current_mode.supported
        let cnc = spec.audio_settings.supported
        let anr = spec.anr.supported
        let spatial = spec.audio_settings.supported
        let windBlock = spec.audio_settings.supported
        let eq = spec.eq.supported
        let multipoint = spec.multipoint.supported
        let autoPause = spec.auto_pause.supported

        self.profiles = profiles
        self.modes = modes
        self.cnc = cnc
        self.anr = anr
        self.spatial = spatial
        self.windBlock = windBlock
        self.eq = eq
        self.multipoint = multipoint
        self.autoPause = autoPause

        var sections: [ControlSection] = []
        if profiles { sections.append(.profiles) }
        if cnc { sections.append(.continuousNoiseControl) }
        if anr { sections.append(.steppedNoiseControl) }
        if eq { sections.append(.equalizer) }
        self.sections = sections

        var accessories: [NoiseAccessory] = []
        if spatial { accessories.append(.spatial) }
        if windBlock { accessories.append(.windBlock) }
        self.noiseAccessories = accessories

        var toggles: [DeviceSettingToggle] = []
        if multipoint { toggles.append(.multipoint) }
        if autoPause { toggles.append(.autoPause) }
        self.settingToggles = toggles
    }
}

/// Strictly scoped supported Bose device families.
public enum DeviceModel: String, Codable, CaseIterable, Sendable, Identifiable {
    case qcUltra2
    case qc35

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .qcUltra2: "QC Ultra"
        case .qc35: "QC 35"
        }
    }

    public var capabilities: DeviceCapabilities {
        DeviceCapabilities(spec: BmapCodec.deviceSpec(for: self))
    }
}
