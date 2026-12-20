import BoseCore
import Foundation
import Testing

@Suite("BoseManager sessions & profiles")
struct BoseManagerTests {
    private let identity = DeviceIdentity(id: "68:f2:1f:0d:f5:11", model: .qcUltra2, bluetoothName: "QC Ultra", productID: 0x4082)

    @Test("HeadphoneDevice.statusSummary uses plain human-readable labels")
    @MainActor
    func statusSummaryLabels() {
        let device = HeadphoneDevice(identity: identity)
        device.phase = .ready
        device.activeModeIndex = 1
        device.audioSettings = AudioSettingsState(cncLevel: 10, ancEnabled: false)
        #expect(device.statusSummary == "Noise Control Off")

        device.activeModeIndex = 0
        device.audioSettings = AudioSettingsState(cncLevel: 0, ancEnabled: true)
        #expect(device.statusSummary == "Quiet")

        device.audioSettings = AudioSettingsState(cncLevel: 4, ancEnabled: true)
        #expect(device.statusSummary == "Quiet · 6/10")
    }

    @Test("Background connect failure resets phase to disconnected without setting lastError")
    @MainActor
    func backgroundConnectFailureIsSilent() async {
        let manager = BoseManager(discovery: FailingDiscovery(), defaults: Self.isolatedDefaults())

        await manager.connect(identity: identity, userInitiated: false)
        #expect(manager.device(for: identity.id)?.phase == .disconnected)
        #expect(manager.lastError == nil)

        await manager.connect(identity: identity, userInitiated: true)
        #expect(manager.device(for: identity.id)?.phase == .failed(BmapError.deviceNotFound(identity.id).localizedDescription))
        #expect(manager.lastError == BmapError.deviceNotFound(identity.id).localizedDescription)
    }

    @Test("Background connect events never tear down a live session")
    @MainActor
    func backgroundConnectKeepsLiveSession() async {
        let discovery = CountingDiscovery()
        let manager = BoseManager(discovery: discovery, defaults: Self.isolatedDefaults())

        await manager.connect(identity: identity, userInitiated: false)
        #expect(manager.device(for: identity.id)?.phase == .ready)
        #expect(manager.device(for: identity.id)?.batteryPercent == 80)

        await manager.connect(identity: identity, userInitiated: false)
        #expect(await discovery.openCount == 1)
        #expect(manager.device(for: identity.id)?.phase == .ready)
    }

    @Test("Profiles persist across manager instances and filter by model")
    @MainActor
    func profilesPersist() {
        let defaults = Self.isolatedDefaults()
        let manager = BoseManager(discovery: FailingDiscovery(), defaults: defaults)
        let custom = UserProfile(name: "Studio", deviceModel: .qcUltra2, eq: EQSettings(bass: 1, mid: 0, treble: 2))
        manager.saveProfile(custom)
        manager.deleteProfile(id: UserProfile.starterProfiles[0].id)

        let reloaded = BoseManager(discovery: FailingDiscovery(), defaults: defaults)
        #expect(reloaded.profiles.contains(custom))
        #expect(!reloaded.profiles.contains { $0.id == UserProfile.starterProfiles[0].id })
        #expect(reloaded.profiles(for: .qcUltra2).allSatisfy { $0.deviceModel == .qcUltra2 })
    }

    private static func isolatedDefaults() -> UserDefaults {
        let name = "bosectl-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

private struct FailingDiscovery: BluetoothDiscovery {
    func pairedBoseDevices() async -> [DiscoveredBoseDevice] { [] }

    func openTransport(
        for identity: DeviceIdentity,
        onDisconnect: @escaping @Sendable () -> Void
    ) async throws -> any BmapTransport {
        throw BmapError.deviceNotFound(identity.id)
    }
}

private actor CountingDiscovery: BluetoothDiscovery {
    private(set) var openCount = 0

    func pairedBoseDevices() async -> [DiscoveredBoseDevice] { [] }

    func openTransport(
        for identity: DeviceIdentity,
        onDisconnect: @escaping @Sendable () -> Void
    ) async throws -> any BmapTransport {
        openCount += 1
        return MockTransport(replies: [Data([0x02, 0x02, 0x03, 0x04, 0x50, 0xFF, 0xFF, 0x00])])
    }
}
