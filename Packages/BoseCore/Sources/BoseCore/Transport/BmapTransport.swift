import Foundation

public struct DiscoveredBoseDevice: Equatable, Sendable, Identifiable {
    public let identity: DeviceIdentity
    public let isBasebandConnected: Bool

    public var id: String { identity.id }

    public init(identity: DeviceIdentity, isBasebandConnected: Bool) {
        self.identity = identity
        self.isBasebandConnected = isBasebandConnected
    }
}

/// Byte-stream transport seam for one headphone RFCOMM session.
public protocol BmapTransport: Sendable {
    var incomingBytes: AsyncStream<Data> { get }
    func write(_ packet: Data) async throws
    func close() async
}

public protocol BluetoothDiscovery: Sendable {
    func pairedBoseDevices() async -> [DiscoveredBoseDevice]
    func openTransport(
        for identity: DeviceIdentity,
        onDisconnect: @escaping @Sendable () -> Void
    ) async throws -> any BmapTransport
}
