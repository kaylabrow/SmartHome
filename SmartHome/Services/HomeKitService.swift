import Foundation
import HomeKit

/// Wraps HomeKit (and Matter via HomeKit) access. Requires the HomeKit
/// entitlement; in the unsigned CI build the framework calls will simply
/// fail gracefully and the rest of the app keeps working.
@MainActor
final class HomeKitService: NSObject, ObservableObject {
    static let shared = HomeKitService()

    private let homeManager = HMHomeManager()
    @Published var homes: [HMHome] = []
    @Published var accessories: [HMAccessory] = []
    // authorizationStatus se omite: la enum HMHomeManagerAuthorizationStatus
    // no es asignable directamente en este SDK y no es necesaria para la app.

    override init() {
        super.init()
        homeManager.delegate = self
    }

    func sync(device: Device) async {
        // Best-effort: find matching accessory by name and toggle.
        for home in homeManager.homes {
            for acc in home.accessories where acc.name == device.name {
                for service in acc.services {
                    if let power = service.characteristics.first(where: { $0.characteristicType == HMCharacteristicTypePowerState }) {
                        try? await power.writeValue(device.isOn)
                    }
                    if let bright = service.characteristics.first(where: { $0.characteristicType == HMCharacteristicTypeBrightness }) {
                        try? await bright.writeValue(device.brightness)
                    }
                }
            }
        }
    }

    func discoverAccessories() async -> [Device] {
        var found: [Device] = []
        for home in homeManager.homes {
            for acc in home.accessories {
                let type: DeviceType
                if acc.services.contains(where: { $0.serviceType == HMServiceTypeLightbulb }) { type = .light }
                else if acc.services.contains(where: { $0.serviceType == HMServiceTypeSwitch }) { type = .switchDevice }
                else if acc.services.contains(where: { $0.serviceType == HMServiceTypeThermostat }) { type = .thermostat }
                else if acc.services.contains(where: { $0.serviceType == HMServiceTypeLockMechanism }) { type = .lock }
                else { type = .unknown }
                found.append(Device(name: acc.name, type: type, protocolType: .homeKit,
                                    roomName: acc.room?.name ?? "HomeKit", isOnline: acc.isReachable))
            }
        }
        return found
    }
}

extension HomeKitService: HMHomeManagerDelegate {
    nonisolated func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        Task { @MainActor in
            self.homes = manager.homes
            var accs: [HMAccessory] = []
            for h in manager.homes { accs.append(contentsOf: h.accessories) }
            self.accessories = accs
        }
    }
}