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
        guard let match = manager.profiles.first(where: { $0.id == profile.id }) else {
            throw IntentError.noProfile
        }
        guard manager.activeDevice?.phase.isReady == true else {
            throw IntentError.noHeadphones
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

    init(_ profile: UserProfile) {
        id = profile.id
        name = profile.name
        symbolName = profile.symbolName
    }
}

struct ProfileQuery: EntityQuery {
    @Dependency private var manager: BoseManager

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ProfileEntity] {
        manager.profiles.filter { identifiers.contains($0.id) }.map(ProfileEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [ProfileEntity] {
        let model = manager.activeDevice?.model
        return manager.profiles
            .filter { model == nil || $0.deviceModel == model }
            .map(ProfileEntity.init)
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

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noHeadphones: "No headphones connected."
        case .noProfile: "Profile not found."
        }
    }
}
