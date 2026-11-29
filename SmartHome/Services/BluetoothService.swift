import Foundation
import CoreBluetooth

/// Central Bluetooth LE. Permite descubrir dispositivos BLE y enviar un comando
/// genérico de encendido/apagado a la primera característica escribible.
///
/// Los dispositivos BLE comerciales usan protocolos propietarios; este servicio
/// cubre el caso genérico y sirve como base para añadir el UUID concreto de cada
/// modelo en el futuro.
final class BluetoothService: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BluetoothService()

    private var central: CBCentralManager!
    private var peripherals: [CBPeripheral] = []
    private var pendingPayloads: [UUID: Data] = [:]

    @Published var discovered: [CBPeripheral] = []
    @Published var isPoweredOn: Bool = false
    @Published var isScanning: Bool = false
    @Published var lastMessage: String?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: - Escaneo

    func scan() {
        guard central.state == .poweredOn else {
            lastMessage = "Bluetooth no está disponible"
            return
        }
        discovered.removeAll()
        isScanning = true
        lastMessage = nil
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self else { return }
            self.central.stopScan()
            self.isScanning = false
            if self.discovered.isEmpty {
                self.lastMessage = "No se encontraron dispositivos BLE"
            }
        }
    }

    // MARK: - Envío

    func send(device: Device) async {
        guard let peripheral = findPeripheral(for: device) else {
            await MainActor.run { self.lastMessage = "Dispositivo BLE no encontrado. Escanéalo primero." }
            return
        }
        let payload = Data([device.isOn ? 0x01 : 0x00])
        pendingPayloads[peripheral.identifier] = payload
        peripheral.delegate = self
        if peripheral.state == .connected {
            peripheral.discoverServices(nil)
        } else {
            central.connect(peripheral, options: nil)
        }
    }

    private func findPeripheral(for device: Device) -> CBPeripheral? {
        if let match = peripherals.first(where: {
            $0.identifier.uuidString.caseInsensitiveCompare(device.host) == .orderedSame
        }) {
            return match
        }
        if let match = discovered.first(where: {
            $0.identifier.uuidString.caseInsensitiveCompare(device.host) == .orderedSame
        }) {
            return match
        }
        return discovered.first { $0.name == device.name }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        isPoweredOn = central.state == .poweredOn
        if !isPoweredOn {
            lastMessage = "Enciende Bluetooth para controlar dispositivos BLE"
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        guard !discovered.contains(where: { $0.identifier == peripheral.identifier }) else { return }
        discovered.append(peripheral)
        peripherals.append(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        lastMessage = "Conectado a \(peripheral.name ?? "dispositivo BLE")"
        peripheral.delegate = self
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        lastMessage = "No se pudo conectar: \(error?.localizedDescription ?? "error desconocido")"
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        lastMessage = "Desconectado de \(peripheral.name ?? "dispositivo BLE")"
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            lastMessage = "Error descubriendo servicios: \(error.localizedDescription)"
            return
        }
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard error == nil, let payload = pendingPayloads[peripheral.identifier] else { return }

        let writable = service.characteristics?.first {
            $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse)
        }
        guard let characteristic = writable else { return }

        let type: CBCharacteristicWriteType = characteristic.properties.contains(.write)
            ? .withResponse
            : .withoutResponse
        peripheral.writeValue(payload, for: characteristic, type: type)
        pendingPayloads.removeValue(forKey: peripheral.identifier)
        lastMessage = "Comando enviado a \(peripheral.name ?? "dispositivo BLE")"
    }
}
