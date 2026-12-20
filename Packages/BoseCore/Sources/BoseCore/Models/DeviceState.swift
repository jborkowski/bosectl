import Foundation

/// Normalizes a Bluetooth MAC address to uppercase colon-separated form.
public func normalizeDeviceID(_ raw: String) -> String {
    raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "-", with: ":")
        .uppercased()
}

public struct DeviceIdentity: Codable, Equatable, Sendable, Identifiable {
    /// Normalized Bluetooth MAC address (e.g. "68:F2:1F:0D:F5:11").
    public let id: String
    public let model: DeviceModel
    public var bluetoothName: String
    public let productID: UInt16
    public var firmware: String?

    public var symbolName: String {
        productID == 0x4062 ? "earbuds" : "headphones"
    }

    public var capabilities: DeviceCapabilities {
        model.capabilities
    }

    public init(
        id: String,
        model: DeviceModel,
        bluetoothName: String,
        productID: UInt16,
        firmware: String? = nil
    ) {
        self.id = normalizeDeviceID(id)
        self.model = model
        self.bluetoothName = bluetoothName
        self.productID = productID
        self.firmware = firmware
    }
}

public enum ConnectionPhase: Codable, Equatable, Sendable {
    case disconnected
    case connecting
    case ready
    case failed(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var isConnecting: Bool {
        if case .connecting = self { return true }
        return false
    }
}

/// Per-device runtime & cached state keyed by normalized Bluetooth MAC address.
public struct DeviceRecord: Codable, Equatable, Sendable, Identifiable {
    public var identity: DeviceIdentity
    public var phase: ConnectionPhase
    public var batteryPercent: Int?
    public var lastUpdated: Date?
    public var activeModeIndex: Int?
    public var modes: [HardwareModeSlot]
    public var audioSettings: AudioSettingsState
    public var eq: EQSettings
    public var multipoint: Bool
    public var autoPause: Bool
    public var anrMode: ANRMode

    public var id: String { identity.id }

    public init(
        identity: DeviceIdentity,
        phase: ConnectionPhase = .disconnected,
        batteryPercent: Int? = nil,
        lastUpdated: Date? = nil,
        activeModeIndex: Int? = nil,
        modes: [HardwareModeSlot] = [],
        audioSettings: AudioSettingsState = AudioSettingsState(),
        eq: EQSettings = .flat,
        multipoint: Bool = true,
        autoPause: Bool = true,
        anrMode: ANRMode = .high
    ) {
        self.identity = identity
        self.phase = phase
        self.batteryPercent = batteryPercent
        self.lastUpdated = lastUpdated
        self.activeModeIndex = activeModeIndex
        self.modes = modes
        self.audioSettings = audioSettings
        self.eq = eq
        self.multipoint = multipoint
        self.autoPause = autoPause
        self.anrMode = anrMode
    }
}
