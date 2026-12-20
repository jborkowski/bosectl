import AppIntents
import BoseCore
import Foundation

struct ToggleNoiseCancellationIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Noise Cancellation"

    @Dependency private var manager: BoseManager

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let device = manager.activeDevice, device.phase.isReady else {
            throw IntentError.noHeadphones
        }
        guard device.capabilities.noiseControl else {
            throw IntentError.unsupportedFeature
        }
        await manager.setANCEnabled(!device.isANCEnabled, deviceID: device.id)
        return .result()
    }
}

struct ApplyProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Headphone Profile"

    @Parameter(title: "Profile")
    var profile: ProfileEntity

    @Dependency private var manager: BoseManager

    init() {}

    init(profile: ProfileEntity) {
        self.profile = profile
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let match = manager.savedProfile(id: profile.id) else {
            throw IntentError.noProfile
        }
        guard let device = manager.activeDevice, device.phase.isReady else {
            throw IntentError.noHeadphones
        }
        guard device.capabilities.profiles && match.matches(device: device.identity) else {
            throw IntentError.unsupportedFeature
        }
        await manager.applyProfile(match)
        return .result()
    }
}

struct ProfileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Profile"
    static let defaultQuery = ProfileQuery()

    let id: UUID
    let name: String
    let symbolName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbolName))
    }

    @MainActor
    init(_ profile: SavedProfile) {
        id = profile.profileID
        name = profile.name
        symbolName = profile.symbolName
    }
}

struct ProfileQuery: EntityQuery {
    @Dependency private var manager: BoseManager

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ProfileEntity] {
        manager.fetchProfiles()
            .filter { identifiers.contains($0.profileID) }
            .map { ProfileEntity($0) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ProfileEntity] {
        if let device = manager.activeDevice {
            return manager.fetchProfiles(for: device.model).map { ProfileEntity($0) }
        }
        return manager.fetchProfiles().map { ProfileEntity($0) }
    }
}

struct BoseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleNoiseCancellationIntent(),
            phrases: ["Toggle noise cancellation in \(.applicationName)"],
            shortTitle: "Noise Cancellation",
            systemImageName: "headphones"
        )
        AppShortcut(
            intent: ApplyProfileIntent(),
            phrases: ["Apply \(\.$profile) in \(.applicationName)"],
            shortTitle: "Apply Profile",
            systemImageName: "slider.horizontal.3"
        )
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case noHeadphones
    case noProfile
    case unsupportedFeature

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noHeadphones: "No headphones connected."
        case .noProfile: "Profile not found."
        case .unsupportedFeature: "Not supported by connected headphones."
        }
    }
}
