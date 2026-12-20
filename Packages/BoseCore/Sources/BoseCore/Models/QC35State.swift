import Foundation

public enum ANRMode: UInt8, Codable, CaseIterable, Sendable, Identifiable {
    case off = 0
    case high = 1
    case wind = 2
    case low = 3

    public var id: UInt8 { rawValue }

    public var displayName: String {
        switch self {
        case .high: "High"
        case .low: "Low"
        case .wind: "Wind"
        case .off: "Off"
        }
    }

    public var isCancellingNoise: Bool {
        self != .off
    }

    public static var orderedCases: [ANRMode] {
        [.high, .low, .wind, .off]
    }
}
