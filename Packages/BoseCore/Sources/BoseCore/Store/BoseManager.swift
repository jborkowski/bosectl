import CBmapCore
import Foundation
import Observation
import SwiftData

/// Owns headphone sessions keyed by Bluetooth MAC and persists devices/profiles via SwiftData.
@MainActor
@Observable
public final class BoseManager {
    @MainActor
    private final class Session {
        let token = UUID()
        let client: BmapClient
        let audioWriter = CoalescingWriter<AudioSettingsState>()
        let eqWriter = CoalescingWriter<EQSettings>()

        init(client: BmapClient) {
            self.client = client
        }

        func cancelWrites() {
            audioWriter.cancel()
            eqWriter.cancel()
        }
    }

    public let modelContainer: ModelContainer
    public private(set) var devices: [HeadphoneDevice] = []
    public private(set) var activeDevice: HeadphoneDevice?
    public private(set) var lastError: String?
    public private(set) var isBluetoothAccessDenied = false
    public private(set) var hasActiveConnection = false
    public private(set) var isRevealedByUser = false

    public var shouldShowMenuBar: Bool {
        hasActiveConnection || isBluetoothAccessDenied || isRevealedByUser || lastError != nil
    }

    public var selectedDeviceID: String? {
        didSet { recomputeActiveDevice() }
    }

    @ObservationIgnored private let discovery: any BluetoothDiscovery
    @ObservationIgnored private let powerMonitor = PowerMonitor()
    @ObservationIgnored private var sessions: [String: Session] = [:]
    @ObservationIgnored private var connectingTokens: [String: UUID] = [:]
    @ObservationIgnored private var isStarted = false

    private var context: ModelContext { modelContainer.mainContext }

    public init(
        discovery: (any BluetoothDiscovery)? = nil,
        modelContainer: ModelContainer? = nil,
        inMemoryStore: Bool = false
    ) {
        self.discovery = discovery ?? IOBluetoothDiscovery()
        self.modelContainer = modelContainer ?? BosePersistence.makeContainer(inMemory: inMemoryStore)
        seedProfilesIfNeeded()
        hydrateSavedDevices()
    }

    public func device(for id: String) -> HeadphoneDevice? {
        let normalized = normalizeDeviceID(id)
        return devices.first { $0.id == normalized }
    }

    public func clearError() {
        lastError = nil
    }

    public func revealMenuBar() {
        isRevealedByUser = true
    }

    public func dismissManualReveal() {
        isRevealedByUser = false
        lastError = nil
    }

    public func selectDevice(mac: String) {
        let normalized = normalizeDeviceID(mac)
        selectedDeviceID = normalized
        let saved = (try? context.fetch(FetchDescriptor<SavedDevice>())) ?? []
        for row in saved {
            row.isSelected = (row.mac == normalized)
        }
        try? context.save()

        if let device = device(for: normalized), !device.phase.isReady && !device.phase.isConnecting {
            Task { await connect(identity: device.identity) }
        }
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        powerMonitor.start(
            onWillSleep: { [weak self] in
                Task { @MainActor in await self?.disconnectAll() }
            },
            onDidWake: { [weak self] in
                Task { @MainActor in await self?.refreshPairedDevices() }
            }
        )

        if let ioDiscovery = discovery as? IOBluetoothDiscovery {
            ioDiscovery.startObserving(
                onDeviceConnected: { [weak self] identity in
                    Task { @MainActor in await self?.connect(identity: identity, userInitiated: false) }
                },
                onDeviceDisconnected: { [weak self] mac in
                    Task { @MainActor in self?.handleDisconnected(mac: mac) }
                },
                onAuthorizationChanged: { [weak self] isDenied, isAllowed in
                    Task { @MainActor in
                        guard let self else { return }
                        self.isBluetoothAccessDenied = isDenied
                        if isAllowed { await self.refreshPairedDevices() }
                    }
                }
            )
            isBluetoothAccessDenied = ioDiscovery.isBluetoothAccessDenied
        }

        Task { await refreshPairedDevices() }
    }

    public func stop() async {
        isStarted = false
        powerMonitor.stop()
        (discovery as? IOBluetoothDiscovery)?.stopObserving()
        await disconnectAll()
    }

    public func refreshPairedDevices() async {
        for item in await discovery.pairedBoseDevices() {
            _ = upsertDevice(identity: item.identity)
            if item.isBasebandConnected {
                await connect(identity: item.identity, userInitiated: false)
            }
        }
        recomputeActiveDevice()
    }

    public func connect(identity: DeviceIdentity, userInitiated: Bool = true) async {
        let id = identity.id
        let device = upsertDevice(identity: identity)

        // Background events must never tear down a live or in-flight session.
        if !userInitiated, sessions[id] != nil || connectingTokens[id] != nil {
            return
        }

        let attemptToken = UUID()
        connectingTokens[id] = attemptToken
        device.phase = .connecting
        recomputeActiveDevice()
        if userInitiated { lastError = nil }

        if let existing = sessions.removeValue(forKey: id) {
            existing.cancelWrites()
            await existing.client.close()
        }

        var openedClient: BmapClient?
        do {
            let transport = try await discovery.openTransport(for: identity) { [weak self] in
                Task { @MainActor in self?.handleDisconnected(mac: id, sessionToken: attemptToken) }
            }
            guard connectingTokens[id] == attemptToken else {
                await transport.close()
                return
            }
            let client = BmapClient(identity: identity, transport: transport) { [weak self] frame in
                Task { @MainActor in self?.handleUnsolicitedFrame(frame, for: id, sessionToken: attemptToken) }
            }
            openedClient = client
            try await client.handshake()
            let record = try await client.fetchFullStatus()
            guard connectingTokens[id] == attemptToken else {
                await client.close()
                return
            }
            let session = Session(client: client)
            sessions[id] = session
            connectingTokens.removeValue(forKey: id)
            device.apply(record)
            syncSavedDevice(identity: record.identity, batteryPercent: record.batteryPercent, connectedNow: true)
            session.audioWriter.seed(device.audioSettings)
            session.eqWriter.seed(device.eq)
            lastError = nil
        } catch {
            if let openedClient {
                await openedClient.close()
            }
            guard connectingTokens[id] == attemptToken else { return }
            connectingTokens.removeValue(forKey: id)
            sessions.removeValue(forKey: id)?.cancelWrites()
            if userInitiated {
                device.phase = .failed(error.localizedDescription)
                lastError = error.localizedDescription
            } else {
                device.phase = .disconnected
            }
        }
        recomputeActiveDevice()
    }

    public func disconnectAll() async {
        connectingTokens.removeAll()
        for id in Array(sessions.keys) {
            if let session = sessions.removeValue(forKey: id) {
                session.cancelWrites()
                await session.client.close()
            }
            device(for: id)?.phase = .disconnected
        }
        recomputeActiveDevice()
    }

    // MARK: - Controls

    public func setAudioSettings(_ settings: AudioSettingsState, deviceID: String) {
        guard let (device, session) = activeSession(for: deviceID, requiring: \.cnc) else { return }
        device.audioSettings = settings
        let client = session.client
        session.audioWriter.submit(
            settings,
            send: { latest, _ in _ = try await client.setAudioSettings(latest) },
            onError: { [weak self] error in self?.lastError = error.localizedDescription }
        )
    }

    public func setANCEnabled(_ enabled: Bool, deviceID: String) async {
        guard let device = device(for: deviceID) else { return }
        if device.capabilities.cnc {
            var settings = device.audioSettings
            settings.ancEnabled = enabled
            setAudioSettings(settings, deviceID: device.id)
        } else if device.capabilities.anr {
            await setANR(enabled ? .high : .off, deviceID: device.id)
        }
    }

    public func setEQ(_ eq: EQSettings, deviceID: String) {
        guard let (device, session) = activeSession(for: deviceID, requiring: \.eq) else { return }
        device.eq = eq
        let client = session.client
        session.eqWriter.submit(
            eq,
            send: { latest, previous in try await client.setEQ(latest, previous: previous) },
            onError: { [weak self] error in self?.lastError = error.localizedDescription }
        )
    }

    public func setANR(_ mode: ANRMode, deviceID: String) async {
        await sendControl(deviceID, requiring: \.anr, { $0.anrMode = mode }) { try await $0.setANR(mode) }
    }

    public func setSettingToggle(_ toggle: DeviceSettingToggle, enabled: Bool, deviceID: String) async {
        switch toggle {
        case .multipoint:
            await sendControl(deviceID, requiring: \.multipoint, { $0.multipoint = enabled }) {
                try await $0.setMultipoint(enabled)
            }
        case .autoPause:
            await sendControl(deviceID, requiring: \.autoPause, { $0.autoPause = enabled }) {
                try await $0.setAutoPause(enabled)
            }
        }
    }

    // MARK: - SwiftData Profiles

    public func fetchProfiles(for model: DeviceModel? = nil) -> [SavedProfile] {
        let sort = [SortDescriptor(\SavedProfile.sortOrder)]
        if let model {
            guard model.capabilities.profiles else { return [] }
            let targetModel = model.rawValue
            let descriptor = FetchDescriptor<SavedProfile>(
                predicate: #Predicate<SavedProfile> { $0.modelRaw == targetModel },
                sortBy: sort
            )
            return (try? context.fetch(descriptor)) ?? []
        }
        let descriptor = FetchDescriptor<SavedProfile>(sortBy: sort)
        return ((try? context.fetch(descriptor)) ?? []).filter { $0.deviceModel.capabilities.profiles }
    }

    public func savedProfile(id: UUID) -> SavedProfile? {
        let descriptor = FetchDescriptor<SavedProfile>(
            predicate: #Predicate<SavedProfile> { $0.profileID == id }
        )
        return try? context.fetch(descriptor).first
    }

    @discardableResult
    public func createProfileFromCurrentSettings() -> SavedProfile? {
        guard let device = activeDevice, device.phase.isReady, device.capabilities.profiles else { return nil }
        let existing = fetchProfiles(for: device.model)
        let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        let caps = device.capabilities
        let profile = SavedProfile(
            name: "Profile \(existing.count + 1)",
            modelRaw: device.model.rawValue,
            sortOrder: nextOrder,
            cncLevel: caps.cnc ? device.audioSettings.cncLevel : 0,
            ancEnabled: caps.cnc ? device.audioSettings.ancEnabled : true,
            windBlock: caps.windBlock ? device.audioSettings.windBlock : false,
            spatialRaw: caps.spatial ? Int(device.audioSettings.spatial.rawValue) : 0,
            bass: caps.eq ? device.eq.bass : 0,
            mid: caps.eq ? device.eq.mid : 0,
            treble: caps.eq ? device.eq.treble : 0
        )
        context.insert(profile)
        try? context.save()
        return profile
    }

    public func updateProfileFromCurrentSettings(_ profile: SavedProfile) {
        guard let device = activeDevice, device.phase.isReady, profile.matches(device: device.identity) else { return }
        let caps = device.capabilities
        profile.hardwareModeIndex = nil
        if caps.cnc {
            profile.audioSettings = device.audioSettings
            if !caps.spatial { profile.spatial = .off }
            if !caps.windBlock { profile.windBlock = false }
        }
        if caps.eq {
            profile.eq = device.eq
        }
        try? context.save()
    }

    public func renameProfile(_ profile: SavedProfile, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        profile.name = trimmed
        try? context.save()
    }

    public func deleteProfile(_ profile: SavedProfile) {
        context.delete(profile)
        try? context.save()
    }

    public func applyProfile(_ profile: SavedProfile) async {
        guard let device = devices.first(where: { profile.matches(device: $0.identity) && $0.phase.isReady }),
              let session = sessions[device.id]
        else { return }

        let caps = device.capabilities
        let previousEQ = device.eq
        var nextAudio: AudioSettingsState?
        var nextEQ: EQSettings?

        if let modeIdx = profile.hardwareModeIndex, caps.modes {
            device.activeModeIndex = modeIdx
        }
        if caps.cnc {
            var audio = profile.audioSettings
            if !caps.windBlock { audio.windBlock = device.audioSettings.windBlock }
            if !caps.spatial { audio.spatial = device.audioSettings.spatial }
            device.audioSettings = audio
            session.audioWriter.markApplied(audio)
            nextAudio = audio
        }
        if caps.eq {
            let eq = profile.eq
            device.eq = eq
            session.eqWriter.markApplied(eq)
            nextEQ = eq
        }

        do {
            try await session.client.applyProfileSettings(audio: nextAudio, eq: nextEQ, previousEQ: previousEQ)
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Persistence Helpers

    private func seedProfilesIfNeeded() {
        let existing = (try? context.fetch(FetchDescriptor<SavedProfile>())) ?? []
        var mutated = false
        for profile in existing where !profile.deviceModel.capabilities.profiles {
            context.delete(profile)
            mutated = true
        }

        let states = (try? context.fetch(FetchDescriptor<StoreState>())) ?? []
        if !states.contains(where: \.didSeedProfiles) {
            context.insert(StoreState(didSeedProfiles: true))
            let remainingValid = existing.filter { $0.deviceModel.capabilities.profiles }
            if remainingValid.isEmpty {
                for starter in SavedProfile.makeStarterProfiles() {
                    context.insert(starter)
                }
            }
            mutated = true
        }

        if mutated {
            try? context.save()
        }
    }

    private func hydrateSavedDevices() {
        let descriptor = FetchDescriptor<SavedDevice>(sortBy: [SortDescriptor(\.lastConnectedAt, order: .reverse)])
        let savedRows = (try? context.fetch(descriptor)) ?? []
        for row in savedRows {
            let device = HeadphoneDevice(identity: row.identity)
            device.batteryPercent = row.lastBatteryPercent
            devices.append(device)
        }
        selectedDeviceID = savedRows.first(where: \.isSelected)?.mac
        recomputeActiveDevice()
    }

    private func findSavedDevice(mac: String) -> SavedDevice? {
        let descriptor = FetchDescriptor<SavedDevice>(
            predicate: #Predicate<SavedDevice> { $0.mac == mac }
        )
        return try? context.fetch(descriptor).first
    }

    private func syncSavedDevice(identity: DeviceIdentity, batteryPercent: Int? = nil, connectedNow: Bool = false) {
        if let existing = findSavedDevice(mac: identity.id) {
            existing.name = identity.bluetoothName
            existing.modelRaw = identity.model.rawValue
            existing.productID = Int(identity.productID)
            if let firmware = identity.firmware { existing.firmware = firmware }
            if let batteryPercent { existing.lastBatteryPercent = batteryPercent }
            if connectedNow { existing.lastConnectedAt = Date() }
        } else {
            let created = SavedDevice(
                mac: identity.id,
                name: identity.bluetoothName,
                modelRaw: identity.model.rawValue,
                productID: Int(identity.productID),
                firmware: identity.firmware,
                lastBatteryPercent: batteryPercent,
                isSelected: false,
                lastConnectedAt: connectedNow ? Date() : .distantPast
            )
            context.insert(created)
        }
        try? context.save()
    }

    // MARK: - Private Helpers

    private func activeSession(
        for deviceID: String,
        requiring capability: KeyPath<DeviceCapabilities, Bool>
    ) -> (HeadphoneDevice, Session)? {
        let id = normalizeDeviceID(deviceID)
        guard let device = device(for: id), device.capabilities[keyPath: capability], let session = sessions[id] else {
            return nil
        }
        return (device, session)
    }

    private func sendControl(
        _ deviceID: String,
        requiring capability: KeyPath<DeviceCapabilities, Bool>,
        _ mutate: (HeadphoneDevice) -> Void,
        _ send: (BmapClient) async throws -> Void
    ) async {
        guard let (device, session) = activeSession(for: deviceID, requiring: capability) else { return }
        mutate(device)
        do { try await send(session.client) } catch { lastError = error.localizedDescription }
    }

    private func upsertDevice(identity: DeviceIdentity) -> HeadphoneDevice {
        syncSavedDevice(identity: identity)
        if let existing = device(for: identity.id) {
            return existing
        }
        let created = HeadphoneDevice(identity: identity)
        devices.append(created)
        return created
    }

    private func recomputeActiveDevice() {
        hasActiveConnection = devices.contains { $0.phase.isReady || $0.phase.isConnecting }
        if let selectedDeviceID, let selected = device(for: selectedDeviceID) {
            activeDevice = selected
            return
        }
        activeDevice = devices.first { $0.phase.isReady }
            ?? devices.first { $0.phase.isConnecting }
            ?? devices.first
    }

    private func handleDisconnected(mac: String, sessionToken: UUID? = nil) {
        let id = normalizeDeviceID(mac)
        if let sessionToken {
            let matchesActive = sessions[id]?.token == sessionToken
            let matchesConnecting = connectingTokens[id] == sessionToken
            guard matchesActive || matchesConnecting else { return }
        }
        connectingTokens.removeValue(forKey: id)
        if let session = sessions.removeValue(forKey: id) {
            session.cancelWrites()
            Task { await session.client.close() }
        }
        device(for: id)?.phase = .disconnected
        recomputeActiveDevice()
        if !hasActiveConnection {
            isRevealedByUser = false
        }
    }

    private func handleUnsolicitedFrame(_ frame: BmapFrame, for deviceID: String, sessionToken: UUID) {
        guard let device = device(for: deviceID),
              let session = sessions[deviceID],
              session.token == sessionToken
        else { return }
        let spec = BmapCodec.deviceSpec(for: device.model)

        if matches(frame, spec.battery) {
            if let pct = try? BmapCodec.parseBattery(frame.payload) {
                device.batteryPercent = pct
                syncSavedDevice(identity: device.identity, batteryPercent: pct)
            }
        } else if matches(frame, spec.audio_settings) {
            guard !session.audioWriter.isRecentlyEdited,
                  let settings = try? BmapCodec.parseAudioSettings(frame.payload)
            else { return }
            device.audioSettings = settings
            session.audioWriter.seed(settings)
        } else if matches(frame, spec.current_mode) {
            if let idx = frame.payload.first {
                device.activeModeIndex = Int(idx)
            }
        } else if matches(frame, spec.eq) {
            guard !session.eqWriter.isRecentlyEdited,
                  let eq = try? BmapCodec.parseEQ(frame.payload)
            else { return }
            device.eq = eq
            session.eqWriter.seed(eq)
        } else if matches(frame, spec.anr) {
            if let anr = try? BmapCodec.parseANR(frame.payload) {
                device.anrMode = anr
            }
        }
    }

    private func matches(_ frame: BmapFrame, _ addr: bmap_addr_t) -> Bool {
        addr.supported && frame.fblock == addr.fblock && frame.funcID == addr.`func`
    }
}
