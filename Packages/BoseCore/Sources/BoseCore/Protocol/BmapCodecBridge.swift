import CBmapCore
import Foundation

public struct BmapFrame: Equatable, Sendable {
    public let fblock: UInt8
    public let funcID: UInt8
    public let op: bmap_op_t
    public let payload: Data

    public init(fblock: UInt8, funcID: UInt8, op: bmap_op_t, payload: Data = Data()) {
        self.fblock = fblock
        self.funcID = funcID
        self.op = op
        self.payload = payload
    }

    init(cFrame: bmap_frame_t) {
        self.fblock = cFrame.fblock
        self.funcID = cFrame.`func`
        self.op = cFrame.op
        let len = Int(cFrame.payload_len)
        self.payload = len > 0 ? withUnsafeBytes(of: cFrame.payload) { Data($0.prefix(len)) } : Data()
    }
}

public enum BmapCodec {
    public static func lookupModel(productID: UInt16) -> DeviceModel? {
        switch bmap_lookup_product_id(productID) {
        case BMAP_DEVICE_QC_ULTRA2: .qcUltra2
        case BMAP_DEVICE_QC35: .qc35
        default: nil
        }
    }

    public static func deviceKind(for model: DeviceModel) -> bmap_device_kind_t {
        switch model {
        case .qcUltra2: BMAP_DEVICE_QC_ULTRA2
        case .qc35: BMAP_DEVICE_QC35
        }
    }

    public static func deviceSpec(for model: DeviceModel) -> bmap_device_spec_t {
        guard let ptr = bmap_get_device_spec(deviceKind(for: model)) else {
            fatalError("Missing static C spec for \(model)")
        }
        return ptr.pointee
    }

    public static func encodePacket(
        fblock: UInt8,
        funcID: UInt8,
        op: bmap_op_t,
        payload: Data = Data()
    ) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: Int(BMAP_HEADER_SIZE) + payload.count)
        var outLen = 0
        let status: bmap_status_t = payload.withUnsafeBytes { raw in
            bmap_encode_packet(
                fblock,
                funcID,
                op,
                raw.bindMemory(to: UInt8.self).baseAddress,
                payload.count,
                &buffer,
                buffer.count,
                &outLen
            )
        }
        guard status == BMAP_OK else {
            throw BmapError.invalidArgument("Failed to encode packet (status \(status.rawValue))")
        }
        return Data(buffer.prefix(outLen))
    }

    /// Removes and decodes the next complete BMAP frame from `buffer`.
    /// Returns nil when more bytes are needed; skips one byte on invalid operator framing.
    public static func popNextFrame(from buffer: inout Data) -> BmapFrame? {
        while buffer.count >= Int(BMAP_HEADER_SIZE) {
            var frame = bmap_frame_t()
            var consumed = 0
            let status = buffer.withUnsafeBytes { raw in
                bmap_parse_frame(raw.bindMemory(to: UInt8.self).baseAddress, buffer.count, &frame, &consumed)
            }
            switch status {
            case BMAP_OK:
                buffer.removeFirst(max(consumed, Int(BMAP_HEADER_SIZE)))
                return BmapFrame(cFrame: frame)
            case BMAP_STATUS_TRUNCATED:
                return nil
            default:
                buffer.removeFirst(1)
            }
        }
        return nil
    }

    public static func parseAllFrames(from data: Data) -> [BmapFrame] {
        guard !data.isEmpty else { return [] }
        let maxFrames = max(1, data.count / Int(BMAP_HEADER_SIZE))
        var cFrames = [bmap_frame_t](repeating: bmap_frame_t(), count: maxFrames)
        var outCount = 0
        let status = data.withUnsafeBytes { raw in
            bmap_parse_all(raw.bindMemory(to: UInt8.self).baseAddress, data.count, &cFrames, maxFrames, &outCount)
        }
        guard status == BMAP_OK, outCount > 0 else { return [] }
        return cFrames.prefix(outCount).map(BmapFrame.init(cFrame:))
    }

    public static func errorName(code: UInt8) -> String {
        bmap_error_name(code).map(String.init(cString:)) ?? "Unknown"
    }

    public static func parseBattery(_ payload: Data) throws -> Int {
        Int(try decodeValue(payload, initial: UInt8(0), "battery", bmap_parse_battery))
    }

    public static func parseFirmware(_ payload: Data) throws -> String {
        try decodeCString(payload, "firmware", bmap_parse_firmware)
    }

    public static func parseProductName(_ payload: Data) throws -> String {
        try decodeCString(payload, "product name", bmap_parse_product_name)
    }

    public static func parseEQ(_ payload: Data) throws -> EQSettings {
        var bands = [bmap_eq_band_t](repeating: bmap_eq_band_t(), count: Int(BMAP_MAX_EQ_BANDS))
        var count = 0
        let status = payload.withUnsafeBytes { raw in
            bmap_parse_eq(raw.bindMemory(to: UInt8.self).baseAddress, payload.count, &bands, &count)
        }
        guard status == BMAP_OK else {
            throw BmapError.invalidResponse("eq status \(status.rawValue)")
        }
        var bass = 0
        var mid = 0
        var treble = 0
        for band in bands.prefix(count) {
            switch band.band_id {
            case 0: bass = Int(band.current)
            case 1: mid = Int(band.current)
            case 2: treble = Int(band.current)
            default: break
            }
        }
        return EQSettings(bass: bass, mid: mid, treble: treble)
    }

    public static func buildEQBand(value: Int, bandID: UInt8) throws -> Data {
        guard EQSettings.range.contains(value) else {
            throw BmapError.invalidArgument("EQ value \(value) out of range -10...10")
        }
        var out = [UInt8](repeating: 0, count: 2)
        guard bmap_build_eq_band(Int8(value), bandID, &out) == BMAP_OK else {
            throw BmapError.invalidArgument("eq band \(bandID) value \(value)")
        }
        return Data(out)
    }

    public static func parseMultipoint(_ payload: Data) throws -> Bool {
        try decodeValue(payload, initial: false, "multipoint", bmap_parse_multipoint)
    }

    public static func parseBool(_ payload: Data) throws -> Bool {
        try decodeValue(payload, initial: false, "bool", bmap_parse_bool)
    }

    public static func buildToggle(_ enabled: Bool) -> Data {
        var out: UInt8 = 0
        bmap_build_toggle(enabled, &out)
        return Data([out])
    }

    public static func parseAudioSettings(_ payload: Data) throws -> AudioSettingsState {
        let cfg = try decodeValue(payload, initial: bmap_audio_settings_t(), "audio_settings", bmap_parse_audio_settings)
        return AudioSettingsState(
            cncLevel: Int(cfg.cnc_level),
            autoCNC: cfg.auto_cnc,
            spatial: spatialMode(cfg.spatial),
            windBlock: cfg.wind_block,
            ancEnabled: cfg.anc_toggle
        )
    }

    public static func buildAudioSettings(_ settings: AudioSettingsState) throws -> Data {
        var cSettings = bmap_audio_settings_t(
            cnc_level: UInt8(min(max(settings.cncLevel, 0), 10)),
            auto_cnc: settings.autoCNC,
            spatial: bmap_spatial_t(rawValue: UInt32(settings.spatial.rawValue)),
            wind_block: settings.windBlock,
            anc_toggle: settings.ancEnabled
        )
        var out = [UInt8](repeating: 0, count: Int(BMAP_AUDIO_SETTINGS_LEN))
        guard bmap_build_audio_settings(&cSettings, &out) == BMAP_OK else {
            throw BmapError.invalidArgument("Invalid audio settings")
        }
        return Data(out)
    }

    public static func parseModeConfig48(_ payload: Data) throws -> HardwareModeSlot {
        let cfg = try decodeValue(payload, initial: bmap_mode_config_t(), "mode_config", bmap_parse_mode_config_48)
        let name = withUnsafeBytes(of: cfg.name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return HardwareModeSlot(
            index: Int(cfg.mode_idx),
            name: name,
            cncLevel: Int(cfg.cnc_level),
            autoCNC: cfg.auto_cnc,
            spatial: spatialMode(cfg.spatial),
            windBlock: cfg.wind_block,
            ancEnabled: cfg.anc_toggle,
            editable: cfg.editable,
            configured: cfg.configured
        )
    }

    public static func parseANR(_ payload: Data) throws -> ANRMode {
        let raw = try decodeValue(payload, initial: BMAP_ANR_OFF, "anr", bmap_parse_anr)
        return ANRMode(rawValue: UInt8(raw.rawValue)) ?? .off
    }

    public static func buildANR(_ mode: ANRMode) throws -> Data {
        var out: UInt8 = 0
        guard bmap_build_anr(bmap_anr_t(rawValue: UInt32(mode.rawValue)), &out) == BMAP_OK else {
            throw BmapError.invalidArgument("Invalid ANR mode")
        }
        return Data([out])
    }

    // MARK: - Private Helpers

    private static func spatialMode(_ raw: bmap_spatial_t) -> SpatialMode {
        SpatialMode(rawValue: UInt8(raw.rawValue)) ?? .off
    }

    private static func decodeValue<T>(
        _ payload: Data,
        initial: T,
        _ label: String,
        _ parse: (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<T>?) -> bmap_status_t
    ) throws -> T {
        var value = initial
        let status = payload.withUnsafeBytes { raw in
            parse(raw.bindMemory(to: UInt8.self).baseAddress, payload.count, &value)
        }
        guard status == BMAP_OK else {
            throw BmapError.invalidResponse("\(label) status \(status.rawValue)")
        }
        return value
    }

    private static func decodeCString(
        _ payload: Data,
        _ label: String,
        _ parse: (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<CChar>?, Int) -> bmap_status_t
    ) throws -> String {
        var buf = [CChar](repeating: 0, count: max(1, payload.count + 1))
        let status = payload.withUnsafeBytes { raw in
            parse(raw.bindMemory(to: UInt8.self).baseAddress, payload.count, &buf, buf.count)
        }
        guard status == BMAP_OK else {
            throw BmapError.invalidResponse("\(label) status \(status.rawValue)")
        }
        return String(decoding: buf.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}
