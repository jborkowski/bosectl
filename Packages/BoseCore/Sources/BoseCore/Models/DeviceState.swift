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

    public var statusLabel: String {
        switch self {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting…"
        case .ready: "Connected"
        case .failed(let message): "Error: \(message)"
        }
    }
}

/// Statically capability-safe device state union.
public enum DeviceCapabilitiesState: Codable, Equatable, Sendable {
    case qcUltra2(QCUltra2State)
    case qc35(QC35State)

    public var model: DeviceModel {
        switch self {
        case .qcUltra2: .qcUltra2
        case .qc35: .qc35
        }
    }

    public var isANCEnabled: Bool {
        switch self {
        case .qcUltra2(let s): s.audioSettings.ancEnabled
        case .qc35(let s): s.anr.isCancellingNoise
        }
    }

    public var activeSummary: String {
        switch self {
        case .qcUltra2(let s):
            if !s.audioSettings.ancEnabled {
                return "Noise Control Off"
            }
            if s.audioSettings.cncLevel == 0 || s.audioSettings.cncLevel == 10 {
                return s.activeModeName
            }
            return "\(s.activeModeName) · \(s.audioSettings.quietLevel)/10"
        case .qc35(let s):
            return s.anr == .off ? "Noise Control Off" : "ANC \(s.anr.displayName)"
        }
    }

    public static func defaultState(for model: DeviceModel) -> DeviceCapabilitiesState {
        switch model {
        case .qcUltra2: .qcUltra2(QCUltra2State())
        case .qc35: .qc35(QC35State())
        }
    }
}

/// Per-device runtime & cached state keyed by normalized Bluetooth MAC address.
public struct DeviceRecord: Codable, Equatable, Sendable, Identifiable {
    public var identity: DeviceIdentity
    public var phase: ConnectionPhase
    public var batteryPercent: Int?
    public var lastUpdated: Date?
    public var capabilities: DeviceCapabilitiesState

    public var id: String { identity.id }

    public init(
        identity: DeviceIdentity,
        phase: ConnectionPhase = .disconnected,
        batteryPercent: Int? = nil,
        lastUpdated: Date? = nil,
        capabilities: DeviceCapabilitiesState? = nil
    ) {
        self.identity = identity
        self.phase = phase
        self.batteryPercent = batteryPercent
        self.lastUpdated = lastUpdated
        self.capabilities = capabilities ?? .defaultState(for: identity.model)
    }

    public var qcUltra2State: QCUltra2State? {
        if case .qcUltra2(let s) = capabilities { return s }
        return nil
    }

    public var qc35State: QC35State? {
        if case .qc35(let s) = capabilities { return s }
        return nil
    }
}
