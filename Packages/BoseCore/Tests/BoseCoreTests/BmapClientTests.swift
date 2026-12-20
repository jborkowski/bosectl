import BoseCore
import CBmapCore
import Foundation
import Testing

actor MockTransport: BmapTransport {
    nonisolated let incomingBytes: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private(set) var sentPackets: [Data] = []
    private var replies: [Data]

    init(replies: [Data]) {
        self.replies = replies
        var cont: AsyncStream<Data>.Continuation!
        self.incomingBytes = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    func write(_ packet: Data) async throws {
        sentPackets.append(packet)
        if !replies.isEmpty {
            continuation.yield(replies.removeFirst())
        }
    }

    func close() async {
        continuation.finish()
    }
}

@Suite("BmapClient Streaming Protocol")
struct BmapClientTests {
    private let ultraIdentity = DeviceIdentity(
        id: "68-f2-1f-0d-f5-11",
        model: .qcUltra2,
        bluetoothName: "Fargo",
        productID: 0x4082
    )

    private let qc35Identity = DeviceIdentity(
        id: "4c:87:5d:aa:bb:cc",
        model: .qc35,
        bluetoothName: "QC35 II",
        productID: 0x4020
    )

    @Test("setAudioSettings sends single SETGET [31.10]")
    func qcUltra2SetAudioSettings() async throws {
        let setReply = Data([0x1F, 0x0A, 0x03, 0x05, 0x02, 0x00, 0x02, 0x01, 0x01])
        let transport = MockTransport(replies: [setReply])
        let client = BmapClient(identity: ultraIdentity, transport: transport, eqBandSpacing: .zero)

        let updated = try await client.setAudioSettings(
            AudioSettingsState(cncLevel: 2, autoCNC: false, spatial: .head, windBlock: true, ancEnabled: true)
        )
        #expect(updated.cncLevel == 2)
        #expect(updated.spatial == .head)
        #expect(updated.windBlock == true)
        #expect(updated.ancEnabled == true)
        #expect(await transport.sentPackets == [Data([0x1F, 0x0A, 0x02, 0x05, 0x02, 0x00, 0x02, 0x01, 0x01])])
    }

    @Test("setEQ sends only bands that changed relative to previous")
    func qcUltra2SetEQDelta() async throws {
        let reply = Data([0x01, 0x07, 0x03, 0x0C, 0xF6, 0x0A, 0x00, 0x00, 0xF6, 0x0A, 0x00, 0x01, 0xF6, 0x0A, 0x00, 0x02])
        let transport = MockTransport(replies: [reply, reply])
        let client = BmapClient(identity: ultraIdentity, transport: transport, eqBandSpacing: .zero)

        try await client.setEQ(
            EQSettings(bass: 0, mid: -2, treble: 4),
            previous: EQSettings(bass: 0, mid: 0, treble: 0)
        )
        #expect(await transport.sentPackets == [
            Data([0x01, 0x07, 0x02, 0x02, 0xFE, 0x01]),
            Data([0x01, 0x07, 0x02, 0x02, 0x04, 0x02]),
        ])
    }

    @Test("QC 35 handshake sends GET [0.1] and rejects EQ immediately")
    func qc35HandshakeAndCapabilities() async throws {
        let initReply = Data([0x00, 0x01, 0x03, 0x02, 0x01, 0x00])
        let anrReply = Data([0x01, 0x06, 0x03, 0x02, 0x01, 0x0B])
        let transport = MockTransport(replies: [initReply, anrReply])
        let client = BmapClient(identity: qc35Identity, transport: transport, eqBandSpacing: .zero)

        try await client.handshake()
        try await client.setANR(.high)

        await #expect(throws: BmapError.unsupportedFeature("eq")) {
            try await client.setEQ(.flat)
        }

        #expect(await transport.sentPackets == [
            Data([0x00, 0x01, 0x01, 0x00]),
            Data([0x01, 0x06, 0x02, 0x01, 0x01]),
        ])
    }

    @Test("Unsolicited STATUS frames are forwarded while matching request resolves")
    func unsolicitedForwarding() async throws {
        final class Collector: @unchecked Sendable {
            var frames: [BmapFrame] = []
        }
        let collector = Collector()
        let combined = Data([
            0x02, 0x02, 0x03, 0x04, 0x4B, 0xFF, 0xFF, 0x00,
            0x1F, 0x0A, 0x03, 0x05, 0x03, 0x00, 0x00, 0x00, 0x01,
        ])
        let transport = MockTransport(replies: [combined])
        let client = BmapClient(identity: ultraIdentity, transport: transport, eqBandSpacing: .zero) { frame in
            collector.frames.append(frame)
        }

        let audio = try await client.fetchAudioSettings()
        #expect(audio.cncLevel == 3)
        #expect(collector.frames.count == 1)
        #expect(collector.frames[0].fblock == 2)
    }
}
