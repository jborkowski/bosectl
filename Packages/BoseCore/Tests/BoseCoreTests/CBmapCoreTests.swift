import CBmapCore
import Foundation
import Testing

@Suite("CBmapCore C17 Protocol & Codecs")
struct CBmapCoreTests {
    @Test("Product ID lookup accepts strictly QC Ultra 2 and QC 35 only")
    func productIDLookup() {
        // Supported
        #expect(bmap_lookup_product_id(0x4062) == BMAP_DEVICE_QC_ULTRA2)
        #expect(bmap_lookup_product_id(0x4082) == BMAP_DEVICE_QC_ULTRA2)
        #expect(bmap_lookup_product_id(0x4083) == BMAP_DEVICE_QC_ULTRA2)
        #expect(bmap_lookup_product_id(0x400C) == BMAP_DEVICE_QC35)
        #expect(bmap_lookup_product_id(0x4020) == BMAP_DEVICE_QC35)

        // Unsupported Bose models must return UNKNOWN
        #expect(bmap_lookup_product_id(0x4039) == BMAP_DEVICE_UNKNOWN) // QC45
        #expect(bmap_lookup_product_id(0x4075) == BMAP_DEVICE_UNKNOWN) // prince
        #expect(bmap_lookup_product_id(0x4024) == BMAP_DEVICE_UNKNOWN) // NC700
        #expect(bmap_lookup_product_id(0x402F) == BMAP_DEVICE_UNKNOWN) // QC Earbuds
        #expect(bmap_lookup_product_id(0x4068) == BMAP_DEVICE_UNKNOWN) // Ultra Open
        #expect(bmap_lookup_product_id(0x0000) == BMAP_DEVICE_UNKNOWN)

        // Accept Bose Bluetooth SIG (0x009E) and USB (0x05A7) vendor IDs only
        #expect(bmap_is_bose_vendor_id(0x009E) == true)
        #expect(bmap_is_bose_vendor_id(0x05A7) == true)
        #expect(bmap_is_bose_vendor_id(0x004C) == false)
    }

    @Test("Device specs match hardware RFCOMM channels and init packets")
    func deviceSpecs() {
        let ultra = bmap_get_device_spec(BMAP_DEVICE_QC_ULTRA2)!.pointee
        #expect(ultra.rfcomm_channel == 2)
        #expect(ultra.has_init_packet == false)
        #expect(ultra.eq.supported == true)
        #expect(ultra.audio_settings.supported == true)
        #expect(ultra.anr.supported == false)

        let qc35 = bmap_get_device_spec(BMAP_DEVICE_QC35)!.pointee
        #expect(qc35.rfcomm_channel == 8)
        #expect(qc35.has_init_packet == true)
        #expect(qc35.init_addr.fblock == 0)
        #expect(qc35.init_addr.`func` == 1)
        #expect(qc35.anr.supported == true)
        #expect(qc35.eq.supported == false)
        #expect(qc35.audio_settings.supported == false)
    }

    @Test("Encode and decode BMAP frames with bounds checks")
    func frameEncodeDecode() {
        var out = [UInt8](repeating: 0, count: 16)
        var outLen: Int = 0
        let payload: [UInt8] = [0x02, 0x00, 0x02, 0x01, 0x01]
        let st = bmap_encode_packet(0x1F, 0x0A, BMAP_OP_SETGET, payload, payload.count, &out, out.count, &outLen)
        #expect(st == BMAP_OK)
        #expect(Array(out.prefix(outLen)) == [0x1F, 0x0A, 0x02, 0x05, 0x02, 0x00, 0x02, 0x01, 0x01])

        // Reject oversized payload (>255)
        let big = [UInt8](repeating: 0, count: 256)
        #expect(bmap_encode_packet(1, 2, BMAP_OP_GET, big, big.count, &out, out.count, &outLen) == BMAP_STATUS_OUT_OF_RANGE)

        // Parse concatenated frames
        let stream: [UInt8] = [
            0x02, 0x02, 0x03, 0x04, 0x50, 0xFF, 0xFF, 0x00, // battery 80%
            0x01, 0x05, 0x03, 0x03, 0x0B, 0x00, 0x03        // cnc 0/10
        ]
        var frames = [bmap_frame_t](repeating: bmap_frame_t(), count: 4)
        var count: Int = 0
        #expect(bmap_parse_all(stream, stream.count, &frames, 4, &count) == BMAP_OK)
        #expect(count == 2)
        #expect(frames[0].fblock == 0x02)
        #expect(frames[0].`func` == 0x02)
        #expect(frames[0].payload_len == 4)
        #expect(frames[1].fblock == 0x01)
        #expect(frames[1].`func` == 0x05)
        #expect(frames[1].payload_len == 3)
    }

    @Test("Captured QC Ultra 2 payloads decode identically to reference")
    func capturedQCUltra2Payloads() throws {
        // captures/20260404-173258_wind-block.json: [2.2] = 50ffff00 -> 80%
        let batteryBytes: [UInt8] = [0x50, 0xFF, 0xFF, 0x00]
        var pct: UInt8 = 0
        #expect(bmap_parse_battery(batteryBytes, batteryBytes.count, &pct) == BMAP_OK)
        #expect(pct == 80)

        // Multi-cell earbuds (0x4062): aggregate component 4 preferred; falls back to lowest bud.
        let earbudBattery: [UInt8] = [
            0x5A, 0x00, 0x00, 0x01, // right 90%
            0x46, 0x00, 0x00, 0x02, // left 70%
            0x64, 0x00, 0x00, 0x03, // case 100%
            0x48, 0x00, 0x00, 0x04, // aggregate 72%
        ]
        #expect(bmap_parse_battery(earbudBattery, earbudBattery.count, &pct) == BMAP_OK)
        #expect(pct == 72)

        let earbudFallback: [UInt8] = [
            0xFF, 0x00, 0x00, 0x01, // right unavailable
            0x3C, 0x00, 0x00, 0x02, // left 60%
            0x50, 0x00, 0x00, 0x03, // case 80%
            0xFF, 0x00, 0x00, 0x04, // aggregate unavailable
        ]
        #expect(bmap_parse_battery(earbudFallback, earbudFallback.count, &pct) == BMAP_OK)
        #expect(pct == 60)

        // [0.5] = "8.2.20+g34cf029"
        let fwBytes = Array("8.2.20+g34cf029".utf8)
        var fwBuf = [CChar](repeating: 0, count: 32)
        #expect(bmap_parse_firmware(fwBytes, fwBytes.count, &fwBuf, fwBuf.count) == BMAP_OK)
        #expect(String(decoding: fwBuf.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == "8.2.20+g34cf029")

        // [1.2] = 00 "Fargo"
        let nameBytes: [UInt8] = [0x00, 0x46, 0x61, 0x72, 0x67, 0x6F]
        var nameBuf = [CChar](repeating: 0, count: 32)
        #expect(bmap_parse_product_name(nameBytes, nameBytes.count, &nameBuf, nameBuf.count) == BMAP_OK)
        #expect(String(decoding: nameBuf.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == "Fargo")

        // [1.5] = 0b0003 -> current 0 of max 10
        let cncBytes: [UInt8] = [0x0B, 0x00, 0x03]
        var cur: UInt8 = 99
        var maxVal: UInt8 = 99
        #expect(bmap_parse_cnc(cncBytes, cncBytes.count, &cur, &maxVal) == BMAP_OK)
        #expect(cur == 0)
        #expect(maxVal == 10)

        // [1.7] = f60a0000 f60afe01 f60afa02 -> bass 0, mid -2, treble -6
        let eqBytes: [UInt8] = [0xF6, 0x0A, 0x00, 0x00, 0xF6, 0x0A, 0xFE, 0x01, 0xF6, 0x0A, 0xFA, 0x02]
        var bands = [bmap_eq_band_t](repeating: bmap_eq_band_t(), count: 3)
        var bandCount: Int = 0
        #expect(bmap_parse_eq(eqBytes, eqBytes.count, &bands, &bandCount) == BMAP_OK)
        #expect(bandCount == 3)
        #expect(bands[0].current == 0)
        #expect(bands[1].current == -2)
        #expect(bands[2].current == -6)
        #expect(bands[0].min_val == -10)
        #expect(bands[0].max_val == 10)

        // [1.10] = 07 -> multipoint enabled
        var mp = false
        let mpBytes: [UInt8] = [0x07]
        #expect(bmap_parse_multipoint(mpBytes, mpBytes.count, &mp) == BMAP_OK)
        #expect(mp == true)

        // [1.11] = 01020f -> sidetone medium (2)
        var stLevel: UInt8 = 0
        let stBytes: [UInt8] = [0x01, 0x02, 0x0F]
        #expect(bmap_parse_sidetone(stBytes, stBytes.count, &stLevel) == BMAP_OK)
        #expect(stLevel == UInt8(BMAP_SIDETONE_MEDIUM.rawValue))
    }

    @Test("ModeConfig 48-byte STATUS places wind_block at [46] and anc_toggle at [47]")
    func modeConfig48StatusOffsets() {
        var payload = [UInt8](repeating: 0, count: 48)
        payload[0] = 4 // custom slot
        payload[1] = 0
        payload[2] = 1
        payload[3] = 1 // editable
        payload[4] = 1 // configured
        payload[5] = 0
        let name = Array("Studio".utf8)
        for (i, b) in name.enumerated() { payload[6 + i] = b }
        payload[42] = 7 // cnc
        payload[43] = 0 // auto_cnc
        payload[44] = 2 // spatial head
        payload[45] = 1 // mirrors editable flag (NOT wind!)
        payload[46] = 0 // wind_block off
        payload[47] = 1 // anc_toggle on

        var cfg = bmap_mode_config_t()
        #expect(bmap_parse_mode_config_48(payload, payload.count, &cfg) == BMAP_OK)
        #expect(cfg.mode_idx == 4)
        #expect(cfg.editable == true)
        #expect(cfg.configured == true)
        #expect(cfg.cnc_level == 7)
        #expect(cfg.spatial == BMAP_SPATIAL_HEAD)
        #expect(cfg.wind_block == false)
        #expect(cfg.anc_toggle == true)

        // Build 40-byte SETGET payload and confirm round-trip parse
        var out40 = [UInt8](repeating: 0, count: 40)
        #expect(bmap_build_mode_config_40(&cfg, &out40) == BMAP_OK)
        #expect(out40[0] == 4)
        #expect(out40[35] == 7)
        #expect(out40[37] == 2)
        #expect(out40[38] == 0)
        #expect(out40[39] == 1)

        var roundTrip = bmap_mode_config_t()
        #expect(bmap_parse_mode_config_48(out40, out40.count, &roundTrip) == BMAP_OK)
        #expect(roundTrip.cnc_level == 7)
        #expect(roundTrip.spatial == BMAP_SPATIAL_HEAD)
        #expect(roundTrip.wind_block == false)
        #expect(roundTrip.anc_toggle == true)
    }

    @Test("QC35 ANR encode/decode round-trip and EQ bounds validation")
    func qc35ANRAndEQValidation() {
        var b: UInt8 = 0
        #expect(bmap_build_anr(BMAP_ANR_HIGH, &b) == BMAP_OK)
        #expect(b == 1)
        var parsed = BMAP_ANR_OFF
        let rawWind: [UInt8] = [2, 0x0B]
        #expect(bmap_parse_anr(rawWind, rawWind.count, &parsed) == BMAP_OK)
        #expect(parsed == BMAP_ANR_WIND)

        var eqOut = [UInt8](repeating: 0, count: 2)
        #expect(bmap_build_eq_band(-6, 2, &eqOut) == BMAP_OK)
        #expect(eqOut == [0xFA, 0x02])
        #expect(bmap_build_eq_band(11, 0, &eqOut) == BMAP_STATUS_OUT_OF_RANGE)
        #expect(bmap_build_eq_band(-11, 0, &eqOut) == BMAP_STATUS_OUT_OF_RANGE)
        #expect(bmap_build_eq_band(0, 3, &eqOut) == BMAP_STATUS_OUT_OF_RANGE)
    }
}
