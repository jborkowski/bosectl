import BoseCore
import Foundation
import SwiftData
import Testing

@Suite("BoseManager sessions & SwiftData profiles")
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
        let manager = BoseManager(discovery: FailingDiscovery(), inMemoryStore: true)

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
        let manager = BoseManager(discovery: discovery, inMemoryStore: true)

        await manager.connect(identity: identity, userInitiated: false)
        #expect(manager.device(for: identity.id)?.phase == .ready)
        #expect(manager.device(for: identity.id)?.batteryPercent == 80)

        await manager.connect(identity: identity, userInitiated: false)
        #expect(await discovery.openCount == 1)
        #expect(manager.device(for: identity.id)?.phase == .ready)
    }

    @Test("Profiles persist in SwiftData across manager instances and filter by model")
    @MainActor
    func profilesPersist() {
        let container = BosePersistence.makeContainer(inMemory: true)
        let manager = BoseManager(discovery: FailingDiscovery(), modelContainer: container)
        let starter = manager.fetchProfiles(for: .qcUltra2)
        #expect(starter.count == 4)

        let custom = SavedProfile(name: "Studio", modelRaw: DeviceModel.qcUltra2.rawValue, sortOrder: 10, bass: 1, mid: 0, treble: 2)
        container.mainContext.insert(custom)
        try? container.mainContext.save()
        manager.deleteProfile(starter[0])

        let reloaded = BoseManager(discovery: FailingDiscovery(), modelContainer: container)
        let allUltra = reloaded.fetchProfiles(for: .qcUltra2)
        #expect(allUltra.contains { $0.profileID == custom.profileID })
        #expect(!allUltra.contains { $0.profileID == starter[0].profileID })
        #expect(allUltra.allSatisfy { $0.deviceModel == .qcUltra2 })
    }

    @Test("Capabilities gate sections, profiles, and EQ for QC 35")
    @MainActor
    func capabilitiesGateQC35() {
        let ultraCaps = DeviceModel.qcUltra2.capabilities
        #expect(ultraCaps.sections == [.profiles, .continuousNoiseControl, .equalizer])
        #expect(ultraCaps.noiseAccessories == [.spatial, .windBlock])
        #expect(ultraCaps.settingToggles == [.multipoint, .autoPause])

        let qc35Caps = DeviceModel.qc35.capabilities
        #expect(qc35Caps.sections == [.steppedNoiseControl])
        #expect(qc35Caps.noiseAccessories.isEmpty)
        #expect(qc35Caps.settingToggles.isEmpty)

        let container = BosePersistence.makeContainer(inMemory: true)
        container.mainContext.insert(SavedProfile(name: "Legacy QC35", modelRaw: DeviceModel.qc35.rawValue))
        try? container.mainContext.save()

        let manager = BoseManager(discovery: FailingDiscovery(), modelContainer: container)
        #expect(manager.fetchProfiles(for: .qc35).isEmpty)
    }

    @Test("Menu bar visibility follows active connection and manual reveal")
    @MainActor
    func menuBarVisibilityState() async {
        let manager = BoseManager(discovery: CountingDiscovery(), inMemoryStore: true)
        #expect(manager.shouldShowMenuBar == false)

        manager.revealMenuBar()
        #expect(manager.shouldShowMenuBar == true)

        manager.dismissManualReveal()
        #expect(manager.shouldShowMenuBar == false)

        await manager.connect(identity: identity, userInitiated: false)
        #expect(manager.hasActiveConnection == true)
        #expect(manager.shouldShowMenuBar == true)

        await manager.disconnectAll()
        #expect(manager.hasActiveConnection == false)
        #expect(manager.shouldShowMenuBar == false)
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
