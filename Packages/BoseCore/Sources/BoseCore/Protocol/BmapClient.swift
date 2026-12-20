import CBmapCore
import Foundation

/// Owns one headphone RFCOMM session with a continuous streaming frame reader.
/// Serializes outbound requests in FIFO order while forwarding unsolicited STATUS frames 24/7.
public actor BmapClient {
    private struct PendingRequest {
        let id: UInt64
        let fblock: UInt8
        let funcID: UInt8
        let continuation: CheckedContinuation<BmapFrame, Error>
        let timer: Task<Void, Never>

        func finish(returning frame: BmapFrame) {
            timer.cancel()
            continuation.resume(returning: frame)
        }

        func finish(throwing error: Error) {
            timer.cancel()
            continuation.resume(throwing: error)
        }
    }

    public let identity: DeviceIdentity
    public let spec: bmap_device_spec_t
    private let transport: any BmapTransport
    private let responseTimeout: Duration
    private let eqBandSpacing: Duration
    private let onUnsolicitedFrame: (@Sendable (BmapFrame) -> Void)?

    private var receiveBuffer = Data()
    private var readerTask: Task<Void, Never>?
    private var activeRequest: PendingRequest?
    private var nextRequestID: UInt64 = 0
    private var queueTail: (id: UInt64, task: Task<Void, Never>)?
    private var collectedModes: [HardwareModeSlot]?
    private var isClosed = false

    public init(
        identity: DeviceIdentity,
        transport: any BmapTransport,
        responseTimeout: Duration = .seconds(3),
        eqBandSpacing: Duration = .milliseconds(50),
        onUnsolicitedFrame: (@Sendable (BmapFrame) -> Void)? = nil
    ) {
        self.identity = identity
        self.spec = BmapCodec.deviceSpec(for: identity.model)
        self.transport = transport
        self.responseTimeout = responseTimeout
        self.eqBandSpacing = eqBandSpacing
        self.onUnsolicitedFrame = onUnsolicitedFrame
    }

    private func startReaderIfNeeded() {
        guard readerTask == nil, !isClosed else { return }
        let stream = transport.incomingBytes
        readerTask = Task { [weak self] in
            for await chunk in stream {
                await self?.consumeBytes(chunk)
            }
            await self?.handleStreamClosed()
        }
    }

    public func handshake() async throws {
        guard spec.has_init_packet else { return }
        _ = try await sendAndAwait(
            fblock: spec.init_addr.fblock,
            funcID: spec.init_addr.`func`,
            op: BMAP_OP_GET,
            allowError: true
        )
    }

    public func close() async {
        guard !isClosed else { return }
        isClosed = true
        readerTask?.cancel()
        readerTask = nil
        activeRequest?.finish(throwing: BmapError.notConnected)
        activeRequest = nil
        queueTail = nil
        collectedModes = nil
        await transport.close()
    }

    // MARK: - Full Status

    public func fetchFullStatus() async throws -> DeviceRecord {
        let battery = try await fetchBattery()
        let firmware = try? await fetchFirmware()
        let name = try? await fetchProductName()

        var updatedIdentity = identity
        if let firmware, !firmware.isEmpty { updatedIdentity.firmware = firmware }
        if let name, !name.isEmpty { updatedIdentity.bluetoothName = name }

        let capabilities: DeviceCapabilitiesState
        switch identity.model {
        case .qcUltra2:
            capabilities = .qcUltra2(
                QCUltra2State(
                    activeModeIndex: try? await fetchCurrentModeIndex(),
                    modes: (try? await fetchAllModes()) ?? QCUltra2State.defaultPresetModes,
                    audioSettings: (try? await fetchAudioSettings()) ?? AudioSettingsState(),
                    eq: (try? await fetchEQ()) ?? .flat,
                    multipoint: (try? await fetchMultipoint()) ?? true,
                    autoPause: (try? await fetchAutoPause()) ?? true
                )
            )
        case .qc35:
            capabilities = .qc35(QC35State(anr: (try? await fetchANR()) ?? .high))
        }

        return DeviceRecord(
            identity: updatedIdentity,
            phase: .ready,
            batteryPercent: battery,
            lastUpdated: Date(),
            capabilities: capabilities
        )
    }

    // MARK: - Shared & Model Operations

    public func fetchBattery() async throws -> Int {
        try await get(spec.battery, "battery", BmapCodec.parseBattery)
    }

    public func fetchFirmware() async throws -> String {
        try await get(spec.firmware, "firmware", BmapCodec.parseFirmware)
    }

    public func fetchProductName() async throws -> String {
        try await get(spec.product_name, "product_name", BmapCodec.parseProductName)
    }

    public func fetchEQ() async throws -> EQSettings {
        try await get(spec.eq, "eq", BmapCodec.parseEQ)
    }

    public func setEQ(_ eq: EQSettings, previous: EQSettings? = nil) async throws {
        let addr = try requireSupported(spec.eq, name: "eq")
        let bands: [(UInt8, Int, Int?)] = [
            (0, eq.bass, previous?.bass),
            (1, eq.mid, previous?.mid),
            (2, eq.treble, previous?.treble),
        ]
        var sentAny = false
        for (bandID, value, prev) in bands where prev != value {
            if sentAny && eqBandSpacing > .zero {
                try await Task.sleep(for: eqBandSpacing)
            }
            let payload = try BmapCodec.buildEQBand(value: value, bandID: bandID)
            _ = try await sendAndAwait(fblock: addr.fblock, funcID: addr.`func`, op: BMAP_OP_SETGET, payload: payload)
            sentAny = true
        }
    }

    public func fetchAudioSettings() async throws -> AudioSettingsState {
        try await get(spec.audio_settings, "audio_settings", BmapCodec.parseAudioSettings)
    }

    @discardableResult
    public func setAudioSettings(_ settings: AudioSettingsState) async throws -> AudioSettingsState {
        let reply = try await write(spec.audio_settings, "audio_settings", payload: BmapCodec.buildAudioSettings(settings))
        return (try? BmapCodec.parseAudioSettings(reply.payload)) ?? settings
    }

    public func fetchCurrentModeIndex() async throws -> Int {
        try await get(spec.current_mode, "current_mode") { payload in
            guard let idx = payload.first else { throw BmapError.invalidResponse("current_mode empty") }
            return Int(idx)
        }
    }

    public func fetchAllModes(drainWindow: Duration = .milliseconds(450)) async throws -> [HardwareModeSlot] {
        let startAddr = try requireSupported(spec.get_all_modes, name: "get_all_modes")
        return try await enqueueSerialized {
            try await self.performFetchAllModes(startAddr: startAddr, drainWindow: drainWindow)
        }
    }

    public func fetchMultipoint() async throws -> Bool {
        try await get(spec.multipoint, "multipoint", BmapCodec.parseMultipoint)
    }

    public func setMultipoint(_ enabled: Bool) async throws {
        try await write(spec.multipoint, "multipoint", payload: BmapCodec.buildToggle(enabled))
    }

    public func fetchAutoPause() async throws -> Bool {
        try await get(spec.auto_pause, "auto_pause", BmapCodec.parseBool)
    }

    public func setAutoPause(_ enabled: Bool) async throws {
        try await write(spec.auto_pause, "auto_pause", payload: BmapCodec.buildToggle(enabled))
    }

    public func fetchANR() async throws -> ANRMode {
        try await get(spec.anr, "anr", BmapCodec.parseANR)
    }

    public func setANR(_ mode: ANRMode) async throws {
        try await write(spec.anr, "anr", payload: BmapCodec.buildANR(mode))
    }

    public func applyProfile(_ profile: UserProfile, previousEQ: EQSettings? = nil) async throws {
        switch identity.model {
        case .qcUltra2:
            if profile.cncLevel != nil || profile.spatial != nil || profile.windBlock != nil || profile.ancEnabled != nil {
                _ = try await setAudioSettings(profile.audioSettings)
            }
            if let eq = profile.eq {
                try await setEQ(eq, previous: previousEQ)
            }
        case .qc35:
            if let anr = profile.anr {
                try await setANR(anr)
            }
        }
    }

    // MARK: - Typed Request Helpers

    private func get<T>(_ addr: bmap_addr_t, _ name: String, _ decode: (Data) throws -> T) async throws -> T {
        let valid = try requireSupported(addr, name: name)
        let frame = try await sendAndAwait(fblock: valid.fblock, funcID: valid.`func`, op: BMAP_OP_GET)
        return try decode(frame.payload)
    }

    @discardableResult
    private func write(
        _ addr: bmap_addr_t,
        _ name: String,
        op: bmap_op_t = BMAP_OP_SETGET,
        payload: Data
    ) async throws -> BmapFrame {
        let valid = try requireSupported(addr, name: name)
        return try await sendAndAwait(fblock: valid.fblock, funcID: valid.`func`, op: op, payload: payload)
    }

    // MARK: - Streaming Demux & FIFO Request Serialization

    private func performFetchAllModes(startAddr: bmap_addr_t, drainWindow: Duration) async throws -> [HardwareModeSlot] {
        guard !isClosed else { throw BmapError.notConnected }
        startReaderIfNeeded()
        collectedModes = []
        defer { collectedModes = nil }
        let packet = try BmapCodec.encodePacket(fblock: startAddr.fblock, funcID: startAddr.`func`, op: BMAP_OP_START)
        try await transport.write(packet)
        try await Task.sleep(for: drainWindow)
        guard !isClosed else { throw BmapError.notConnected }
        return (collectedModes ?? []).sorted { $0.index < $1.index }
    }

    private func consumeBytes(_ chunk: Data) {
        receiveBuffer.append(chunk)
        while let frame = BmapCodec.popNextFrame(from: &receiveBuffer) {
            routeFrame(frame)
        }
    }

    private func routeFrame(_ frame: BmapFrame) {
        if let active = activeRequest, active.fblock == frame.fblock, active.funcID == frame.funcID {
            activeRequest = nil
            active.finish(returning: frame)
            return
        }
        if collectedModes != nil,
           spec.mode_config.supported,
           frame.fblock == spec.mode_config.fblock,
           frame.funcID == spec.mode_config.`func`,
           frame.op == BMAP_OP_STATUS,
           let slot = try? BmapCodec.parseModeConfig48(frame.payload) {
            collectedModes?.append(slot)
            return
        }
        if frame.op == BMAP_OP_STATUS {
            onUnsolicitedFrame?(frame)
        }
    }

    private func handleStreamClosed() {
        isClosed = true
        activeRequest?.finish(throwing: BmapError.notConnected)
        activeRequest = nil
    }

    private func enqueueSerialized<T: Sendable>(
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        nextRequestID &+= 1
        let id = nextRequestID
        let previous = queueTail?.task
        let task = Task<T, Error> {
            await previous?.value
            try Task.checkCancellation()
            return try await operation()
        }
        let sentinel = Task<Void, Never> { _ = try? await task.value }
        queueTail = (id, sentinel)
        defer {
            if queueTail?.id == id {
                queueTail = nil
            }
        }
        return try await task.value
    }

    private func sendAndAwait(
        fblock: UInt8,
        funcID: UInt8,
        op: bmap_op_t,
        payload: Data = Data(),
        allowError: Bool = false
    ) async throws -> BmapFrame {
        let packet = try BmapCodec.encodePacket(fblock: fblock, funcID: funcID, op: op, payload: payload)
        let matched = try await enqueueSerialized {
            try await self.performSingleExchange(packet: packet, fblock: fblock, funcID: funcID)
        }
        if matched.op == BMAP_OP_ERROR && !allowError {
            let code = matched.payload.first ?? 0
            if code == UInt8(BMAP_ERR_OP_NOT_SUPP_AUTH.rawValue) {
                throw BmapError.authRequired(fblock: fblock, funcID: funcID)
            }
            throw BmapError.deviceError(
                code: code,
                name: BmapCodec.errorName(code: code),
                fblock: fblock,
                funcID: funcID
            )
        }
        return matched
    }

    private func performSingleExchange(packet: Data, fblock: UInt8, funcID: UInt8) async throws -> BmapFrame {
        guard !isClosed else { throw BmapError.notConnected }
        startReaderIfNeeded()
        nextRequestID &+= 1
        let requestID = nextRequestID

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<BmapFrame, Error>) in
                let timer = Task { [weak self, timeout = responseTimeout] in
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled else { return }
                    await self?.failActiveRequest(id: requestID, error: BmapError.timeout)
                }
                self.activeRequest = PendingRequest(
                    id: requestID,
                    fblock: fblock,
                    funcID: funcID,
                    continuation: cont,
                    timer: timer
                )

                Task { [weak self, transport = self.transport] in
                    do {
                        try await transport.write(packet)
                    } catch {
                        await self?.failActiveRequest(id: requestID, error: error)
                    }
                }
            }
        } onCancel: {
            Task { [weak self] in
                await self?.failActiveRequest(id: requestID, error: CancellationError())
            }
        }
    }

    private func failActiveRequest(id: UInt64, error: Error) {
        guard let active = activeRequest, active.id == id else { return }
        activeRequest = nil
        active.finish(throwing: error)
    }

    private func requireSupported(_ addr: bmap_addr_t, name: String) throws -> bmap_addr_t {
        guard addr.supported else {
            throw BmapError.unsupportedFeature(name)
        }
        return addr
    }
}
