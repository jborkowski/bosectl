import CBmapCore
import CoreAudio
import CoreBluetooth
import Foundation
@preconcurrency import IOBluetooth

/// Retains outbound write buffers until `rfcommChannelWriteComplete` fires (even after
/// caller timeout) using monotonic tokens so IOBluetooth never reads freed memory.
@MainActor
private final class RFCOMMDelegateProxy: NSObject, IOBluetoothRFCOMMChannelDelegate {
    private final class InFlightWrite {
        let buffer: NSMutableData
        var continuation: CheckedContinuation<Void, Error>?
        var timer: Task<Void, Never>?

        init(data: Data, continuation: CheckedContinuation<Void, Error>) {
            self.buffer = NSMutableData(data: data)
            self.continuation = continuation
        }

        func finish(status: IOReturn) {
            timer?.cancel()
            timer = nil
            guard let cont = continuation else { return }
            continuation = nil
            if status == kIOReturnSuccess {
                cont.resume()
            } else {
                cont.resume(throwing: BmapError.writeFailed(status))
            }
        }
    }

    private var channelContinuation: CheckedContinuation<Void, Error>?
    private var channelTimer: Task<Void, Never>?
    private nonisolated(unsafe) var incomingContinuation: AsyncStream<Data>.Continuation?
    private var inFlightWrites: [UInt: InFlightWrite] = [:]
    private var nextWriteToken: UInt = 1
    private let onDisconnect: @Sendable () -> Void

    let incomingStream: AsyncStream<Data>

    init(onDisconnect: @escaping @Sendable () -> Void) {
        self.onDisconnect = onDisconnect
        var streamCont: AsyncStream<Data>.Continuation?
        self.incomingStream = AsyncStream<Data> { cont in
            streamCont = cont
        }
        self.incomingContinuation = streamCont
        super.init()
    }

    func waitForChannelOpen(timeout: Duration = .seconds(8)) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.channelContinuation = cont
            self.channelTimer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                self?.finishChannelOpen(throwing: BmapError.timeout)
            }
        }
    }

    func write(_ data: Data, to channel: IOBluetoothRFCOMMChannel, timeout: Duration = .seconds(3)) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let token = nextWriteToken
            nextWriteToken &+= 1
            if nextWriteToken == 0 { nextWriteToken = 1 }
            let write = InFlightWrite(data: data, continuation: cont)
            inFlightWrites[token] = write

            // Keep `write` retained in `inFlightWrites` until `rfcommChannelWriteComplete` fires or stream closes.
            write.timer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled, let pending = self?.inFlightWrites[token] else { return }
                pending.finish(status: kIOReturnTimeout)
            }

            let status = channel.writeAsync(
                write.buffer.mutableBytes,
                length: UInt16(write.buffer.length),
                refcon: UnsafeMutableRawPointer(bitPattern: token)
            )
            if status != kIOReturnSuccess {
                inFlightWrites.removeValue(forKey: token)?.finish(status: status)
            }
        }
    }

    func finishStream() {
        finishChannelOpen(throwing: BmapError.notConnected)
        let pending = Array(inFlightWrites.values)
        inFlightWrites.removeAll()
        for write in pending {
            write.finish(status: kIOReturnNotOpen)
        }
        incomingContinuation?.finish()
        incomingContinuation = nil
    }

    private func finishChannelOpen(throwing error: Error? = nil) {
        channelTimer?.cancel()
        channelTimer = nil
        guard let cont = channelContinuation else { return }
        channelContinuation = nil
        if let error {
            cont.resume(throwing: error)
        } else {
            cont.resume()
        }
    }

    // MARK: - IOBluetoothRFCOMMChannelDelegate

    nonisolated func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        Task { @MainActor [weak self] in
            self?.finishChannelOpen(throwing: error == kIOReturnSuccess ? nil : BmapError.channelOpenFailed(error))
        }
    }

    nonisolated func rfcommChannelWriteComplete(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!,
        refcon: UnsafeMutableRawPointer!,
        status error: IOReturn
    ) {
        let token = refcon.map { UInt(bitPattern: $0) }
        Task { @MainActor [weak self] in
            guard let self, let token else { return }
            self.inFlightWrites.removeValue(forKey: token)?.finish(status: error)
        }
    }

    nonisolated func rfcommChannelData(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!,
        data dataPointer: UnsafeMutableRawPointer!,
        length dataLength: Int
    ) {
        guard let dataPointer, dataLength > 0 else { return }
        let chunk = Data(bytes: dataPointer, count: dataLength)
        incomingContinuation?.yield(chunk)
    }

    nonisolated func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.finishStream()
            self.onDisconnect()
        }
    }
}

/// Byte-stream RFCOMM transport owned strictly on `@MainActor`.
public final class IOBluetoothRFCOMMTransport: BmapTransport, @unchecked Sendable {
    public let incomingBytes: AsyncStream<Data>

    @MainActor private var channel: IOBluetoothRFCOMMChannel?
    @MainActor private var delegateProxy: RFCOMMDelegateProxy?
    @MainActor private var isClosed = false

    @MainActor
    fileprivate init(channel: IOBluetoothRFCOMMChannel, proxy: RFCOMMDelegateProxy) {
        self.channel = channel
        self.delegateProxy = proxy
        self.incomingBytes = proxy.incomingStream
    }

    public func write(_ packet: Data) async throws {
        guard !packet.isEmpty else { return }
        guard packet.count <= Int(UInt16.max) else {
            throw BmapError.invalidArgument("Packet exceeds RFCOMM write length")
        }
        try await performWrite(packet)
    }

    @MainActor
    private func performWrite(_ packet: Data) async throws {
        guard !isClosed, let channel, let proxy = delegateProxy else {
            throw BmapError.notConnected
        }
        try await proxy.write(packet, to: channel)
    }

    public func close() async {
        await MainActor.run {
            guard !self.isClosed else { return }
            self.isClosed = true
            self.channel?.setDelegate(nil)
            self.channel?.close()
            self.channel = nil
            self.delegateProxy?.finishStream()
            self.delegateProxy = nil
        }
    }
}

/// Discovers supported Bose headphones and opens event-driven RFCOMM byte streams.
@MainActor
public final class IOBluetoothDiscovery: BluetoothDiscovery {
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var observerTarget: BluetoothNotificationTarget?
    private var centralManager: CBCentralManager?
    private var authProxy: CBAuthDelegateProxy?
    private var audioDevicesListener: AudioObjectPropertyListenerBlock?
    private var lastConnectedAudioMACs: Set<String> = []

    public init() {}

    public var isBluetoothAccessDenied: Bool {
        let auth = CBManager.authorization
        return auth == .denied || auth == .restricted
    }

    public func startObserving(
        onDeviceConnected: @escaping @Sendable (DeviceIdentity) -> Void,
        onDeviceDisconnected: @escaping @Sendable (String) -> Void,
        onAuthorizationChanged: @escaping @Sendable (_ isDenied: Bool, _ isAllowed: Bool) -> Void = { _, _ in }
    ) {
        stopObserving()
        startAuthMonitor(onAuthorizationChanged: onAuthorizationChanged)
        startBluetoothNotifications(onDeviceConnected: onDeviceConnected, onDeviceDisconnected: onDeviceDisconnected)
        startCoreAudioMonitor(onDeviceConnected: onDeviceConnected, onDeviceDisconnected: onDeviceDisconnected)
    }

    public func stopObserving() {
        if let listener = audioDevicesListener {
            var addr = Self.audioDevicesPropertyAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, listener)
            audioDevicesListener = nil
        }
        centralManager?.delegate = nil
        centralManager = nil
        authProxy = nil
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.values.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
        observerTarget = nil
    }

    private func startAuthMonitor(onAuthorizationChanged: @escaping @Sendable (_ isDenied: Bool, _ isAllowed: Bool) -> Void) {
        let proxy = CBAuthDelegateProxy(onAuthorizationChanged: onAuthorizationChanged)
        self.authProxy = proxy
        self.centralManager = CBCentralManager(
            delegate: proxy,
            queue: nil,
            options: [CBCentralManagerOptionShowPowerAlertKey: false]
        )
    }

    private func startBluetoothNotifications(
        onDeviceConnected: @escaping @Sendable (DeviceIdentity) -> Void,
        onDeviceDisconnected: @escaping @Sendable (String) -> Void
    ) {
        let target = BluetoothNotificationTarget(
            onConnected: { device in
                guard let identity = Self.makeIdentity(from: device) else { return }
                onDeviceConnected(identity)
            },
            onDisconnected: { device in
                let mac = normalizeDeviceID(device.addressString ?? "")
                guard !mac.isEmpty else { return }
                onDeviceDisconnected(mac)
            }
        )
        self.observerTarget = target
        self.connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: target,
            selector: #selector(BluetoothNotificationTarget.deviceConnected(_:device:))
        )
    }

    private func startCoreAudioMonitor(
        onDeviceConnected: @escaping @Sendable (DeviceIdentity) -> Void,
        onDeviceDisconnected: @escaping @Sendable (String) -> Void
    ) {
        lastConnectedAudioMACs = Self.connectedBluetoothAudioMACs()
        var addr = Self.audioDevicesPropertyAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                let currentMACs = Self.connectedBluetoothAudioMACs()
                let added = currentMACs.subtracting(self.lastConnectedAudioMACs)
                let removed = self.lastConnectedAudioMACs.subtracting(currentMACs)
                self.lastConnectedAudioMACs = currentMACs

                removed.forEach(onDeviceDisconnected)
                guard !added.isEmpty,
                      let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]
                else { return }
                var seen = Set<String>()
                for device in paired {
                    guard let identity = Self.makeIdentity(from: device),
                          added.contains(identity.id),
                          seen.insert(identity.id).inserted
                    else { continue }
                    onDeviceConnected(identity)
                }
            }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, listener) == noErr {
            audioDevicesListener = listener
        }
    }

    public nonisolated func pairedBoseDevices() async -> [DiscoveredBoseDevice] {
        await MainActor.run {
            guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
                return []
            }
            let connectedMACs = Self.connectedBluetoothAudioMACs()
            var byID: [String: DiscoveredBoseDevice] = [:]
            var order: [String] = []
            for device in paired {
                guard let identity = Self.makeIdentity(from: device) else { continue }
                let connected = device.isConnected() || connectedMACs.contains(identity.id)
                // macOS returns duplicate IOBluetoothDevice entries for the same MAC.
                if let existing = byID[identity.id] {
                    byID[identity.id] = DiscoveredBoseDevice(
                        identity: existing.identity,
                        isBasebandConnected: existing.isBasebandConnected || connected
                    )
                } else {
                    byID[identity.id] = DiscoveredBoseDevice(
                        identity: identity,
                        isBasebandConnected: connected
                    )
                    order.append(identity.id)
                }
            }
            return order.compactMap { byID[$0] }
        }
    }

    public nonisolated func openTransport(
        for identity: DeviceIdentity,
        onDisconnect: @escaping @Sendable () -> Void
    ) async throws -> any BmapTransport {
        let (device, openedChannel, proxy) = try await MainActor.run {
            guard let device = Self.findPairedDevice(mac: identity.id) else {
                throw BmapError.deviceNotFound(identity.id)
            }

            let channelID = BmapCodec.deviceSpec(for: identity.model).rfcomm_channel
            let proxy = RFCOMMDelegateProxy(onDisconnect: onDisconnect)
            var ch: IOBluetoothRFCOMMChannel?
            let status = device.openRFCOMMChannelAsync(&ch, withChannelID: channelID, delegate: proxy)
            guard status == kIOReturnSuccess, let ch else {
                throw BmapError.channelOpenFailed(status)
            }
            return (device, ch, proxy)
        }

        do {
            try await proxy.waitForChannelOpen(timeout: .seconds(8))
            // Let the headset finish its initial connect burst before the first query.
            try await Task.sleep(for: .milliseconds(300))
        } catch {
            await MainActor.run {
                openedChannel.setDelegate(nil)
                openedChannel.close()
                proxy.finishStream()
            }
            throw error
        }

        return await MainActor.run {
            if let target = self.observerTarget {
                self.disconnectNotifications[identity.id]?.unregister()
                self.disconnectNotifications[identity.id] = device.register(
                    forDisconnectNotification: target,
                    selector: #selector(BluetoothNotificationTarget.deviceDisconnected(_:device:))
                )
            }
            return IOBluetoothRFCOMMTransport(channel: openedChannel, proxy: proxy)
        }
    }

    private static func findPairedDevice(mac: String) -> IOBluetoothDevice? {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return paired.first { normalizeDeviceID($0.addressString ?? "") == mac && $0.isConnected() }
            ?? paired.first { normalizeDeviceID($0.addressString ?? "") == mac }
            ?? IOBluetoothDevice(addressString: mac)
    }

    private static func makeIdentity(from device: IOBluetoothDevice) -> DeviceIdentity? {
        guard let pid = readProductID(from: device),
              let model = BmapCodec.lookupModel(productID: pid)
        else {
            return nil
        }
        let mac = normalizeDeviceID(device.addressString ?? "")
        guard !mac.isEmpty else { return nil }
        let name = device.name?.isEmpty == false ? device.name! : model.displayName
        return DeviceIdentity(id: mac, model: model, bluetoothName: name, productID: pid)
    }

    private static func readProductID(from device: IOBluetoothDevice) -> UInt16? {
        let pnpUUID = IOBluetoothSDPUUID.uuid16(BluetoothSDPUUID16(kBluetoothSDPUUID16ServiceClassPnPInformation.rawValue))
        guard let record = device.getServiceRecord(for: pnpUUID) else {
            return nil
        }
        if let vendorAttr = record.getAttributeDataElement(BluetoothSDPServiceAttributeID(kBluetoothSDPAttributeDeviceIdentifierVendorID.rawValue)),
           let vendorNum = vendorAttr.getNumberValue()?.uint16Value,
           !bmap_is_bose_vendor_id(vendorNum) {
            return nil
        }
        guard let productAttr = record.getAttributeDataElement(BluetoothSDPServiceAttributeID(kBluetoothSDPAttributeDeviceIdentifierProductID.rawValue)),
              let productNum = productAttr.getNumberValue()?.uint16Value
        else {
            return nil
        }
        return productNum
    }

    private static var audioDevicesPropertyAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    /// Returns MAC addresses of Bluetooth audio devices currently connected in CoreAudio.
    /// Needed on macOS 27 where IOBluetoothDevice.isConnected() can report false for active audio links.
    private static func connectedBluetoothAudioMACs() -> Set<String> {
        var propAddr = audioDevicesPropertyAddress
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &propAddr, 0, nil, &size) == noErr,
              size > 0
        else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propAddr, 0, nil, &size, &deviceIDs) == noErr else {
            return []
        }
        let macRegex = try? NSRegularExpression(pattern: "([0-9A-Fa-f]{2}[:\\-]){5}[0-9A-Fa-f]{2}")
        var macs = Set<String>()
        for devID in deviceIDs {
            var transport: UInt32 = 0
            var tSize = UInt32(MemoryLayout<UInt32>.size)
            var tAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(devID, &tAddr, 0, nil, &tSize, &transport) == noErr,
                  transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE,
                  let uid = copyStringProperty(devID, selector: kAudioDevicePropertyDeviceUID),
                  let match = macRegex?.firstMatch(in: uid, range: NSRange(uid.startIndex..., in: uid)),
                  let range = Range(match.range, in: uid)
            else { continue }
            macs.insert(normalizeDeviceID(String(uid[range])))
        }
        return macs
    }

    private static func copyStringProperty(_ devID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanaged: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, &unmanaged) == noErr,
              let value = unmanaged?.takeRetainedValue()
        else { return nil }
        return value as String
    }
}

private final class BluetoothNotificationTarget: NSObject {
    let onConnected: (IOBluetoothDevice) -> Void
    let onDisconnected: (IOBluetoothDevice) -> Void

    init(
        onConnected: @escaping (IOBluetoothDevice) -> Void,
        onDisconnected: @escaping (IOBluetoothDevice) -> Void
    ) {
        self.onConnected = onConnected
        self.onDisconnected = onDisconnected
    }

    @objc func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        onConnected(device)
    }

    @objc func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        onDisconnected(device)
    }
}

private final class CBAuthDelegateProxy: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
    private let onAuthorizationChanged: @Sendable (_ isDenied: Bool, _ isAllowed: Bool) -> Void

    init(onAuthorizationChanged: @escaping @Sendable (_ isDenied: Bool, _ isAllowed: Bool) -> Void) {
        self.onAuthorizationChanged = onAuthorizationChanged
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let auth = CBManager.authorization
        let isDenied = (auth == .denied || auth == .restricted)
        let isAllowed = (auth == .allowedAlways && central.state == .poweredOn)
        Task { @MainActor in
            self.onAuthorizationChanged(isDenied, isAllowed)
        }
    }
}
