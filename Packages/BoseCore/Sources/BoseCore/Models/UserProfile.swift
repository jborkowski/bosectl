import Foundation

/// Composite user profile scoped to a device model (and optionally a specific device MAC).
/// Bundles hardware mode, noise control, spatial audio, and 3-band EQ into one click.
public struct UserProfile: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var symbolName: String
    public var deviceModel: DeviceModel
    /// Optional specific device MAC. When nil, applies to any device of `deviceModel`.
    public var deviceID: String?

    // QC Ultra 2 fields
    public var hardwareModeIndex: Int?
    public var cncLevel: Int?
    public var ancEnabled: Bool?
    public var windBlock: Bool?
    public var spatial: SpatialMode?
    public var eq: EQSettings?

    // QC 35 fields
    public var anr: ANRMode?

    public init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = "slider.horizontal.3",
        deviceModel: DeviceModel,
        deviceID: String? = nil,
        hardwareModeIndex: Int? = nil,
        cncLevel: Int? = nil,
        ancEnabled: Bool? = nil,
        windBlock: Bool? = nil,
        spatial: SpatialMode? = nil,
        eq: EQSettings? = nil,
        anr: ANRMode? = nil
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.deviceModel = deviceModel
        self.deviceID = deviceID.map(normalizeDeviceID)
        self.hardwareModeIndex = hardwareModeIndex
        self.cncLevel = cncLevel
        self.ancEnabled = ancEnabled
        self.windBlock = windBlock
        self.spatial = spatial
        self.eq = eq
        self.anr = anr
    }

    public func matches(device: DeviceIdentity) -> Bool {
        guard device.model == deviceModel else { return false }
        if let deviceID {
            return normalizeDeviceID(deviceID) == device.id
        }
        return true
    }

    /// Noise control fields viewed as one value, so profiles and live headphones share the same editor.
    public var audioSettings: AudioSettingsState {
        get {
            AudioSettingsState(
                cncLevel: cncLevel ?? 0,
                spatial: spatial ?? .off,
                windBlock: windBlock ?? false,
                ancEnabled: ancEnabled ?? true
            )
        }
        set {
            cncLevel = newValue.cncLevel
            spatial = newValue.spatial
            windBlock = newValue.windBlock
            ancEnabled = newValue.ancEnabled
        }
    }

    public static let starterProfiles: [UserProfile] = [
        UserProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000101")!,
            name: "Deep Work",
            symbolName: "brain.head.profile",
            deviceModel: .qcUltra2,
            hardwareModeIndex: 0,
            cncLevel: 0,
            ancEnabled: true,
            windBlock: false,
            spatial: .off,
            eq: EQSettings(bass: 0, mid: 0, treble: 0)
        ),
        UserProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000102")!,
            name: "Music Boost",
            symbolName: "music.note",
            deviceModel: .qcUltra2,
            hardwareModeIndex: 2,
            cncLevel: 0,
            ancEnabled: true,
            windBlock: false,
            spatial: .room,
            eq: EQSettings(bass: 3, mid: 0, treble: 2)
        ),
        UserProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000103")!,
            name: "Calls",
            symbolName: "phone.fill",
            deviceModel: .qcUltra2,
            hardwareModeIndex: 1,
            cncLevel: 8,
            ancEnabled: true,
            windBlock: true,
            spatial: .off,
            eq: EQSettings(bass: -2, mid: 4, treble: 1)
        ),
        UserProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000104")!,
            name: "Aware",
            symbolName: "ear",
            deviceModel: .qcUltra2,
            hardwareModeIndex: 1,
            cncLevel: 10,
            ancEnabled: false,
            windBlock: false,
            spatial: .off,
            eq: .flat
        ),
        UserProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000201")!,
            name: "High ANC",
            symbolName: "shield.fill",
            deviceModel: .qc35,
            anr: .high
        ),
        UserProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000202")!,
            name: "Low ANC",
            symbolName: "shield.lefthalf.filled",
            deviceModel: .qc35,
            anr: .low
        ),
        UserProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000203")!,
            name: "ANC Off",
            symbolName: "ear",
            deviceModel: .qc35,
            anr: .off
        ),
    ]
}
