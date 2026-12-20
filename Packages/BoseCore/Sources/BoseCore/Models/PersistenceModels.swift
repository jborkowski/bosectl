import Foundation
import SwiftData

@Model
public final class SavedDevice {
    @Attribute(.unique) public var mac: String
    public var name: String
    public var modelRaw: String
    public var productID: Int
    public var firmware: String?
    public var lastBatteryPercent: Int?
    public var isSelected: Bool
    public var lastConnectedAt: Date

    public init(
        mac: String,
        name: String,
        modelRaw: String,
        productID: Int,
        firmware: String? = nil,
        lastBatteryPercent: Int? = nil,
        isSelected: Bool = false,
        lastConnectedAt: Date = .distantPast
    ) {
        self.mac = normalizeDeviceID(mac)
        self.name = name
        self.modelRaw = modelRaw
        self.productID = productID
        self.firmware = firmware
        self.lastBatteryPercent = lastBatteryPercent
        self.isSelected = isSelected
        self.lastConnectedAt = lastConnectedAt
    }

    public var deviceModel: DeviceModel {
        DeviceModel(rawValue: modelRaw) ?? .qcUltra2
    }

    public var identity: DeviceIdentity {
        DeviceIdentity(
            id: mac,
            model: deviceModel,
            bluetoothName: name,
            productID: UInt16(clamping: productID),
            firmware: firmware
        )
    }
}

@Model
public final class SavedProfile {
    @Attribute(.unique) public var profileID: UUID
    public var name: String
    public var symbolName: String
    public var modelRaw: String
    public var deviceMAC: String?
    public var sortOrder: Int

    public var hardwareModeIndex: Int?
    public var cncLevel: Int
    public var ancEnabled: Bool
    public var windBlock: Bool
    public var spatialRaw: Int
    public var bass: Int
    public var mid: Int
    public var treble: Int

    public init(
        profileID: UUID = UUID(),
        name: String,
        symbolName: String = "slider.horizontal.3",
        modelRaw: String,
        deviceMAC: String? = nil,
        sortOrder: Int = 0,
        hardwareModeIndex: Int? = nil,
        cncLevel: Int = 0,
        ancEnabled: Bool = true,
        windBlock: Bool = false,
        spatialRaw: Int = 0,
        bass: Int = 0,
        mid: Int = 0,
        treble: Int = 0
    ) {
        self.profileID = profileID
        self.name = name
        self.symbolName = symbolName
        self.modelRaw = modelRaw
        self.deviceMAC = deviceMAC.map(normalizeDeviceID)
        self.sortOrder = sortOrder
        self.hardwareModeIndex = hardwareModeIndex
        self.cncLevel = min(max(cncLevel, 0), 10)
        self.ancEnabled = ancEnabled
        self.windBlock = windBlock
        self.spatialRaw = spatialRaw
        self.bass = min(max(bass, EQSettings.range.lowerBound), EQSettings.range.upperBound)
        self.mid = min(max(mid, EQSettings.range.lowerBound), EQSettings.range.upperBound)
        self.treble = min(max(treble, EQSettings.range.lowerBound), EQSettings.range.upperBound)
    }

    public var deviceModel: DeviceModel {
        DeviceModel(rawValue: modelRaw) ?? .qcUltra2
    }

    public var spatial: SpatialMode {
        get { SpatialMode(rawValue: UInt8(clamping: spatialRaw)) ?? .off }
        set { spatialRaw = Int(newValue.rawValue) }
    }

    public var audioSettings: AudioSettingsState {
        get {
            AudioSettingsState(
                cncLevel: cncLevel,
                spatial: spatial,
                windBlock: windBlock,
                ancEnabled: ancEnabled
            )
        }
        set {
            cncLevel = newValue.cncLevel
            spatial = newValue.spatial
            windBlock = newValue.windBlock
            ancEnabled = newValue.ancEnabled
        }
    }

    public var eq: EQSettings {
        get { EQSettings(bass: bass, mid: mid, treble: treble) }
        set {
            bass = newValue.bass
            mid = newValue.mid
            treble = newValue.treble
        }
    }

    public func matches(device: DeviceIdentity) -> Bool {
        guard device.capabilities.profiles, device.model.rawValue == modelRaw else { return false }
        if let deviceMAC {
            return normalizeDeviceID(deviceMAC) == device.id
        }
        return true
    }

    public static func makeStarterProfiles() -> [SavedProfile] {
        [
            SavedProfile(
                profileID: UUID(uuidString: "00000000-0000-0000-0000-000000000101")!,
                name: "Deep Work",
                symbolName: "brain.head.profile",
                modelRaw: DeviceModel.qcUltra2.rawValue,
                sortOrder: 0,
                hardwareModeIndex: 0,
                cncLevel: 0,
                ancEnabled: true,
                windBlock: false,
                spatialRaw: Int(SpatialMode.off.rawValue)
            ),
            SavedProfile(
                profileID: UUID(uuidString: "00000000-0000-0000-0000-000000000102")!,
                name: "Music Boost",
                symbolName: "music.note",
                modelRaw: DeviceModel.qcUltra2.rawValue,
                sortOrder: 1,
                hardwareModeIndex: 2,
                cncLevel: 0,
                ancEnabled: true,
                windBlock: false,
                spatialRaw: Int(SpatialMode.room.rawValue),
                bass: 3,
                mid: 0,
                treble: 2
            ),
            SavedProfile(
                profileID: UUID(uuidString: "00000000-0000-0000-0000-000000000103")!,
                name: "Calls",
                symbolName: "phone.fill",
                modelRaw: DeviceModel.qcUltra2.rawValue,
                sortOrder: 2,
                hardwareModeIndex: 1,
                cncLevel: 8,
                ancEnabled: true,
                windBlock: true,
                spatialRaw: Int(SpatialMode.off.rawValue),
                bass: -2,
                mid: 4,
                treble: 1
            ),
            SavedProfile(
                profileID: UUID(uuidString: "00000000-0000-0000-0000-000000000104")!,
                name: "Aware",
                symbolName: "ear",
                modelRaw: DeviceModel.qcUltra2.rawValue,
                sortOrder: 3,
                hardwareModeIndex: 1,
                cncLevel: 10,
                ancEnabled: false,
                windBlock: false,
                spatialRaw: Int(SpatialMode.off.rawValue)
            ),
        ]
    }
}

@Model
public final class StoreState {
    public var didSeedProfiles: Bool

    public init(didSeedProfiles: Bool = false) {
        self.didSeedProfiles = didSeedProfiles
    }
}

public enum BosePersistence {
    public static let schema = Schema([SavedDevice.self, SavedProfile.self, StoreState.self])

    public static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        if !inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            if let container = try? ModelContainer(for: schema, configurations: [config]) {
                return container
            }
        }
        let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: [memoryConfig])
    }
}
