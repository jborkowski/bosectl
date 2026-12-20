import Foundation

public struct EQSettings: Codable, Equatable, Sendable {
    public var bass: Int
    public var mid: Int
    public var treble: Int

    public static let flat = EQSettings(bass: 0, mid: 0, treble: 0)
    public static let range: ClosedRange<Int> = -10...10

    public init(bass: Int, mid: Int, treble: Int) {
        self.bass = min(max(bass, Self.range.lowerBound), Self.range.upperBound)
        self.mid = min(max(mid, Self.range.lowerBound), Self.range.upperBound)
        self.treble = min(max(treble, Self.range.lowerBound), Self.range.upperBound)
    }

    public var isFlat: Bool {
        bass == 0 && mid == 0 && treble == 0
    }

    public static func format(_ v: Int) -> String {
        if v > 0 { return "+\(v)" }
        if v < 0 { return "−\(-v)" }
        return "0"
    }
}

public enum SpatialMode: UInt8, Codable, CaseIterable, Sendable, Identifiable {
    case off = 0
    case room = 1
    case head = 2

    public var id: UInt8 { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .room: "Still"
        case .head: "Motion"
        }
    }
}

public struct AudioSettingsState: Codable, Equatable, Sendable {
    /// Inverted scale: 0 = max ANC, 10 = most ambient.
    public var cncLevel: Int
    public var autoCNC: Bool
    public var spatial: SpatialMode
    public var windBlock: Bool
    public var ancEnabled: Bool

    public var quietLevel: Int {
        get { 10 - cncLevel }
        set { cncLevel = min(max(10 - newValue, 0), 10) }
    }

    public init(
        cncLevel: Int = 0,
        autoCNC: Bool = false,
        spatial: SpatialMode = .off,
        windBlock: Bool = false,
        ancEnabled: Bool = true
    ) {
        self.cncLevel = min(max(cncLevel, 0), 10)
        self.autoCNC = autoCNC
        self.spatial = spatial
        self.windBlock = windBlock
        self.ancEnabled = ancEnabled
    }
}

public struct HardwareModeSlot: Codable, Equatable, Sendable, Identifiable {
    public var index: Int
    public var name: String
    public var cncLevel: Int
    public var autoCNC: Bool
    public var spatial: SpatialMode
    public var windBlock: Bool
    public var ancEnabled: Bool
    public var editable: Bool
    public var configured: Bool

    public var id: Int { index }

    public init(
        index: Int,
        name: String,
        cncLevel: Int,
        autoCNC: Bool = false,
        spatial: SpatialMode = .off,
        windBlock: Bool = false,
        ancEnabled: Bool = true,
        editable: Bool = false,
        configured: Bool = true
    ) {
        self.index = index
        self.name = name
        self.cncLevel = cncLevel
        self.autoCNC = autoCNC
        self.spatial = spatial
        self.windBlock = windBlock
        self.ancEnabled = ancEnabled
        self.editable = editable
        self.configured = configured
    }

    public static func modeName(index: Int?, modes: [HardwareModeSlot], ancEnabled: Bool) -> String {
        if let idx = index {
            if let slot = modes.first(where: { $0.index == idx }) {
                return slot.name
            }
            switch idx {
            case 0: return "Quiet"
            case 1: return "Aware"
            case 2: return "Immersion"
            case 3: return "Cinema"
            default: return "Mode \(idx)"
            }
        }
        return ancEnabled ? "ANC" : "Off"
    }

    public static let defaultPresetModes: [HardwareModeSlot] = [
        HardwareModeSlot(index: 0, name: "Quiet", cncLevel: 0, spatial: .off, windBlock: false, ancEnabled: true, editable: false),
        HardwareModeSlot(index: 1, name: "Aware", cncLevel: 10, spatial: .off, windBlock: false, ancEnabled: false, editable: false),
        HardwareModeSlot(index: 2, name: "Immersion", cncLevel: 0, spatial: .head, windBlock: false, ancEnabled: true, editable: false),
        HardwareModeSlot(index: 3, name: "Cinema", cncLevel: 0, spatial: .room, windBlock: false, ancEnabled: true, editable: false),
    ]
}
