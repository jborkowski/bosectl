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

public struct QC35State: Codable, Equatable, Sendable {
    public var anr: ANRMode
    public var sidetone: SidetoneLevel
    public var voicePromptsEnabled: Bool
    public var voicePromptLanguageID: UInt8
    public var actionButtonAction: UInt8?

    public init(
        anr: ANRMode = .high,
        sidetone: SidetoneLevel = .off,
        voicePromptsEnabled: Bool = true,
        voicePromptLanguageID: UInt8 = 1,
        actionButtonAction: UInt8? = nil
    ) {
        self.anr = anr
        self.sidetone = sidetone
        self.voicePromptsEnabled = voicePromptsEnabled
        self.voicePromptLanguageID = voicePromptLanguageID
        self.actionButtonAction = actionButtonAction
    }
}
