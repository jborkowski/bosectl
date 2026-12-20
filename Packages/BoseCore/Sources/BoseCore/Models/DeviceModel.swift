import Foundation

/// Strictly scoped supported Bose headphone models.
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

    public var fullName: String {
        switch self {
        case .qcUltra2: "Bose QC Ultra Headphones"
        case .qc35: "Bose QuietComfort 35"
        }
    }

    public var symbolName: String {
        switch self {
        case .qcUltra2: "headphones"
        case .qc35: "headphones"
        }
    }

    public var supportsEQ: Bool { self == .qcUltra2 }
    public var supportsCNC: Bool { self == .qcUltra2 }
    public var supportsANR: Bool { self == .qc35 }
    public var supportsSpatial: Bool { self == .qcUltra2 }
    public var supportsModes: Bool { self == .qcUltra2 }
    public var supportsMultipoint: Bool { self == .qcUltra2 }
    public var supportsAutoPause: Bool { self == .qcUltra2 }
    public var supportsAutoAnswer: Bool { self == .qcUltra2 }
    public var supportsWindBlock: Bool { self == .qcUltra2 }
}

public enum SidetoneLevel: UInt8, Codable, CaseIterable, Sendable, Identifiable {
    case off = 0
    case high = 1
    case medium = 2
    case low = 3

    public var id: UInt8 { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    public static var orderedCases: [SidetoneLevel] {
        [.off, .low, .medium, .high]
    }
}

public struct ButtonConfigState: Codable, Equatable, Sendable {
    public var buttonID: UInt8
    public var event: UInt8
    public var action: UInt8
    public var supportedMask: UInt32

    public init(buttonID: UInt8, event: UInt8, action: UInt8, supportedMask: UInt32 = 0) {
        self.buttonID = buttonID
        self.event = event
        self.action = action
        self.supportedMask = supportedMask
    }
}
