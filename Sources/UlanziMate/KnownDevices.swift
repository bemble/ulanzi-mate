import Foundation
import UlanziDevices

/// Where the set of device models seen before is stored.
protocol KnownDevicesStore: Sendable {
    func load() -> Set<DeviceModel>
    func save(_ models: Set<DeviceModel>)
}

/// ``KnownDevicesStore`` backed by `UserDefaults`.
struct UserDefaultsKnownDevicesStore: KnownDevicesStore {
    private let key = "knownDeviceModels"

    func load() -> Set<DeviceModel> {
        let raw = UserDefaults.standard.stringArray(forKey: key) ?? []
        return Set(raw.compactMap(DeviceModel.init(rawValue:)))
    }

    func save(_ models: Set<DeviceModel>) {
        UserDefaults.standard.set(models.map(\.rawValue).sorted(), forKey: key)
    }
}

/// An in-memory store, for tests and previews.
final class InMemoryKnownDevicesStore: KnownDevicesStore, @unchecked Sendable {
    /// Only used from the main actor.
    private(set) var stored: Set<DeviceModel>

    init(_ models: Set<DeviceModel> = []) {
        stored = models
    }

    func load() -> Set<DeviceModel> {
        stored
    }

    func save(_ models: Set<DeviceModel>) {
        stored = models
    }
}
