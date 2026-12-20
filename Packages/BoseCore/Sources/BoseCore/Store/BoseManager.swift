import CBmapCore
import Foundation
import Observation

/// Owns headphone sessions keyed by Bluetooth MAC and exposes granular observable device state.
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

    public private(set) var devices: [HeadphoneDevice] = []
    public private(set) var activeDevice: HeadphoneDevice?
    public private(set) var profiles: [UserProfile]
    public private(set) var lastError: String?
    public private(set) var isBluetoothAccessDenied = false

    public var selectedDeviceID: String? {
        didSet { recomputeActiveDevice() }
    }

    public var showBatteryInMenuBar: Bool {
        didSet { defaults.set(showBatteryInMenuBar, forKey: Self.showBatteryKey) }
    }

    @ObservationIgnored private let discovery: any BluetoothDiscovery
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let powerMonitor = PowerMonitor()
    @ObservationIgnored private var sessions: [String: Session] = [:]
    @ObservationIgnored private var connectingTokens: [String: UUID] = [:]
    @ObservationIgnored private var isStarted = false

    private static let profilesKey = "profiles"
    private static let showBatteryKey = "showBatteryInMenuBar"

    public init(discovery: (any BluetoothDiscovery)? = nil, defaults: UserDefaults = .standard) {
        self.discovery = discovery ?? IOBluetoothDiscovery()
        self.defaults = defaults
        self.showBatteryInMenuBar = defaults.bool(forKey: Self.showBatteryKey)
        self.profiles = defaults.data(forKey: Self.profilesKey)
            .flatMap { try? JSONDecoder().decode([UserProfile].self, from: $0) }
            ?? UserProfile.starterProfiles
    }

    public func device(for id: String) -> HeadphoneDevice? {
        let normalized = normalizeDeviceID(id)
        return devices.first { $0.id == normalized }
    }

    public func profiles(for model: DeviceModel) -> [UserProfile] {
        profiles.filter { $0.deviceModel == model }
    }

    public func clearError() {
        lastError = nil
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
        guard let (device, session) = activeSession(for: deviceID, model: .qcUltra2) else { return }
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
        switch device.model {
        case .qcUltra2:
            var settings = device.audioSettings
            settings.ancEnabled = enabled
            setAudioSettings(settings, deviceID: device.id)
        case .qc35:
            await setANR(enabled ? .high : .off, deviceID: device.id)
        }
    }

    public func setEQ(_ eq: EQSettings, deviceID: String) {
        guard let (device, session) = activeSession(for: deviceID, model: .qcUltra2) else { return }
        device.eq = eq
        let client = session.client
        session.eqWriter.submit(
            eq,
            send: { latest, previous in try await client.setEQ(latest, previous: previous) },
            onError: { [weak self] error in self?.lastError = error.localizedDescription }
        )
    }

    public func setANR(_ mode: ANRMode, deviceID: String) async {
        await sendControl(deviceID, model: .qc35, { $0.anrMode = mode }) { try await $0.setANR(mode) }
    }

    public func setMultipoint(_ enabled: Bool, deviceID: String) async {
        await sendControl(deviceID, model: .qcUltra2, { $0.multipoint = enabled }) { try await $0.setMultipoint(enabled) }
    }

    public func setAutoPause(_ enabled: Bool, deviceID: String) async {
        await sendControl(deviceID, model: .qcUltra2, { $0.autoPause = enabled }) { try await $0.setAutoPause(enabled) }
    }

    // MARK: - Profiles

    public func saveProfile(_ profile: UserProfile) {
        if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        persistProfiles()
    }

    public func deleteProfile(id: UUID) {
        profiles.removeAll { $0.id == id }
        persistProfiles()
    }

    @discardableResult
    public func saveCurrentSettings(as profile: UserProfile? = nil) -> UserProfile? {
        guard let device = activeDevice, device.phase.isReady else { return nil }
        var saved = profile ?? UserProfile(name: "Profile \(profiles(for: device.model).count + 1)", deviceModel: device.model)
        switch device.model {
        case .qcUltra2:
            saved.hardwareModeIndex = nil
            saved.audioSettings = device.audioSettings
            saved.eq = device.eq
        case .qc35:
            saved.anr = device.anrMode
        }
        saveProfile(saved)
        return saved
    }

    public func applyProfile(_ profile: UserProfile) async {
        guard let device = devices.first(where: { profile.matches(device: $0.identity) && $0.phase.isReady }),
              let session = sessions[device.id]
        else { return }

        let previousEQ = device.eq
        switch device.model {
        case .qcUltra2:
            if let modeIdx = profile.hardwareModeIndex { device.activeModeIndex = modeIdx }
            if let cnc = profile.cncLevel { device.audioSettings.cncLevel = cnc }
            if let anc = profile.ancEnabled { device.audioSettings.ancEnabled = anc }
            if let wind = profile.windBlock { device.audioSettings.windBlock = wind }
            if let spatial = profile.spatial { device.audioSettings.spatial = spatial }
            if let eq = profile.eq { device.eq = eq }
            session.audioWriter.markApplied(device.audioSettings)
            session.eqWriter.markApplied(device.eq)
        case .qc35:
            if let anr = profile.anr { device.anrMode = anr }
        }

        do {
            try await session.client.applyProfile(profile, previousEQ: previousEQ)
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Private Helpers

    private func activeSession(for deviceID: String, model: DeviceModel) -> (HeadphoneDevice, Session)? {
        let id = normalizeDeviceID(deviceID)
        guard let device = device(for: id), device.model == model, let session = sessions[id] else { return nil }
        return (device, session)
    }

    private func sendControl(
        _ deviceID: String,
        model: DeviceModel,
        _ mutate: (HeadphoneDevice) -> Void,
        _ send: (BmapClient) async throws -> Void
    ) async {
        guard let (device, session) = activeSession(for: deviceID, model: model) else { return }
        mutate(device)
        do { try await send(session.client) } catch { lastError = error.localizedDescription }
    }

    private func upsertDevice(identity: DeviceIdentity) -> HeadphoneDevice {
        if let existing = device(for: identity.id) {
            return existing
        }
        let created = HeadphoneDevice(identity: identity)
        devices.append(created)
        return created
    }

    private func recomputeActiveDevice() {
        if let selectedDeviceID, let selected = device(for: selectedDeviceID) {
            activeDevice = selected
            return
        }
        activeDevice = devices.first { $0.phase.isReady }
            ?? devices.first { $0.phase.isConnecting }
            ?? devices.first
    }

    private func persistProfiles() {
        defaults.set(try? JSONEncoder().encode(profiles), forKey: Self.profilesKey)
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
            }
        } else if device.model == .qcUltra2, matches(frame, spec.audio_settings) {
            guard !session.audioWriter.isRecentlyEdited,
                  let settings = try? BmapCodec.parseAudioSettings(frame.payload)
            else { return }
            device.audioSettings = settings
            session.audioWriter.seed(settings)
        } else if device.model == .qcUltra2, matches(frame, spec.current_mode) {
            if let idx = frame.payload.first {
                device.activeModeIndex = Int(idx)
            }
        } else if device.model == .qcUltra2, matches(frame, spec.eq) {
            guard !session.eqWriter.isRecentlyEdited,
                  let eq = try? BmapCodec.parseEQ(frame.payload)
            else { return }
            device.eq = eq
            session.eqWriter.seed(eq)
        } else if device.model == .qc35, matches(frame, spec.anr) {
            if let anr = try? BmapCodec.parseANR(frame.payload) {
                device.anrMode = anr
            }
        }
    }

    private func matches(_ frame: BmapFrame, _ addr: bmap_addr_t) -> Bool {
        addr.supported && frame.fblock == addr.fblock && frame.funcID == addr.`func`
    }
}
