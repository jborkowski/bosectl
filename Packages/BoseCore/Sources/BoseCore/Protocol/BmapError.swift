import Foundation

public enum BmapError: Error, LocalizedError, Equatable, Sendable {
    case notConnected
    case timeout
    case unsupportedFeature(String)
    case authRequired(fblock: UInt8, funcID: UInt8)
    case deviceError(code: UInt8, name: String, fblock: UInt8, funcID: UInt8)
    case desync(expectedFblock: UInt8, expectedFunc: UInt8, gotFblock: UInt8, gotFunc: UInt8)
    case invalidResponse(String)
    case invalidArgument(String)
    case bluetoothUnavailable
    case deviceNotFound(String)
    case channelOpenFailed(Int32)
    case writeFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            "Headphones are not connected."
        case .timeout:
            "Timed out waiting for headphones response."
        case .unsupportedFeature(let name):
            "This headphone model does not support \(name)."
        case .authRequired(let fblock, let funcID):
            "Authentication required by firmware for [\(fblock).\(funcID)]."
        case .deviceError(let code, let name, let fblock, let funcID):
            "Device error \(name) (\(code)) for [\(fblock).\(funcID)]."
        case .desync(let ef, let efn, let gf, let gfn):
            "Protocol desync: expected [\(ef).\(efn)], got [\(gf).\(gfn)]."
        case .invalidResponse(let detail):
            "Invalid BMAP response: \(detail)"
        case .invalidArgument(let detail):
            "Invalid argument: \(detail)"
        case .bluetoothUnavailable:
            "Bluetooth is unavailable or permission was denied."
        case .deviceNotFound(let id):
            "Bluetooth device \(id) was not found."
        case .channelOpenFailed(let status):
            "Failed to open RFCOMM channel (status \(status))."
        case .writeFailed(let status):
            "Failed to write to RFCOMM channel (status \(status))."
        }
    }
}
