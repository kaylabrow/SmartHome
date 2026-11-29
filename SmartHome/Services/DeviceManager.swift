import Foundation
import SwiftData
import Combine

@MainActor
final class DeviceManager: ObservableObject {
    static let shared = DeviceManager()

    @Published var devices: [Device] = []
    @Published var rooms: [Room] = []
    @Published var scenes: [HomeScene] = []
    @Published var isScanning: Bool = false
    @Published var lastError: String?

    private var modelContext: ModelContext?

    func configure(context: ModelContext) {
        self.modelContext = context
        reload()
        seedDefaultsIfNeeded()
    }

    func reload() {
        guard let ctx = modelContext else { return }
        let d = (try? ctx.fetch(FetchDescriptor<Device>(sortBy: [SortDescriptor(\.addedAt, order: .reverse)]))) ?? []
        let r = (try? ctx.fetch(FetchDescriptor<Room>(sortBy: [SortDescriptor(\.order)]))) ?? []
        let s = (try? ctx.fetch(FetchDescriptor<HomeScene>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        devices = d
        rooms = r
        scenes = s
    }

    private func seedDefaultsIfNeeded() {
        guard let ctx = modelContext, rooms.isEmpty else { return }
        let defaults = [
            Room(name: "Sala", icon: "sofa.fill", colorHex: "#007AFF", order: 0),
            Room(name: "Cocina", icon: "fork.knife", colorHex: "#FF9500", order: 1),
            Room(name: "Dormitorio", icon: "bed.double.fill", colorHex: "#AF52DE", order: 2),
            Room(name: "Baño", icon: "shower.fill", colorHex: "#34C759", order: 3),
            Room(name: "Exterior", icon: "tree.fill", colorHex: "#30D158", order: 4),
        ]
        for r in defaults { ctx.insert(r) }
        try? ctx.save()
        reload()
    }

    // MARK: - Devices
    func addDevice(_ device: Device) {
        guard let ctx = modelContext else { return }
        ctx.insert(device)
        try? ctx.save()
        reload()
    }

    func deleteDevice(_ device: Device) {
        guard let ctx = modelContext else { return }
        ctx.delete(device)
        try? ctx.save()
        reload()
    }

    func updateDevice(_ device: Device) {
        guard let ctx = modelContext else { return }
        try? ctx.save()
        reload()
    }

    /// Reenvía el estado actual del dispositivo (útil si estaba apagado o sin red).
    func resend(_ device: Device) {
        Task { await ProtocolBridge.shared.send(device: device) }
    }

    func toggle(_ device: Device) {
        setPower(device, on: !device.isOn)
    }

    /// Enciende o apaga explícitamente un dispositivo y persiste el estado.
    /// Usar este método (en lugar de toggle) cuando se conoce el estado deseado,
    /// por ejemplo tras un gesto de arrastre.
    func setPower(_ device: Device, on: Bool) {
        guard device.isOn != on else {
            // Asegura que el estado visual se sincroniza aunque no cambie.
            updateDevice(device)
            return
        }
        device.isOn = on
        // Dispatch to the right protocol handler
        Task { await ProtocolBridge.shared.send(device: device) }
        updateDevice(device)
    }

    func setBrightness(_ device: Device, value: Int) {
        device.brightness = max(0, min(100, value))
        device.isOn = device.brightness > 0
        Task { await ProtocolBridge.shared.send(device: device) }
        updateDevice(device)
    }

    func setColor(_ device: Device, r: Double, g: Double, b: Double, brightness: Int? = nil) {
        device.colorRed = r
        device.colorGreen = g
        device.colorBlue = b
        if let brightness { device.brightness = brightness }
        device.isOn = true
        Task { await ProtocolBridge.shared.send(device: device) }
        updateDevice(device)
    }

    func setTemperature(_ device: Device, value: Double) {
        device.temperature = value
        Task { await ProtocolBridge.shared.send(device: device) }
        updateDevice(device)
    }

    func setPosition(_ device: Device, value: Int) {
        device.position = max(0, min(100, value))
        Task { await ProtocolBridge.shared.send(device: device) }
        updateDevice(device)
    }

    func setLocked(_ device: Device, locked: Bool) {
        device.isLocked = locked
        Task { await ProtocolBridge.shared.send(device: device) }
        updateDevice(device)
    }

    // MARK: - Rooms
    func addRoom(_ room: Room) {
        guard let ctx = modelContext else { return }
        ctx.insert(room)
        try? ctx.save()
        reload()
    }

    func deleteRoom(_ room: Room) {
        guard let ctx = modelContext else { return }
        ctx.delete(room)
        try? ctx.save()
        reload()
    }

    // MARK: - Scenes
    func addScene(_ scene: HomeScene) {
        guard let ctx = modelContext else { return }
        ctx.insert(scene)
        try? ctx.save()
        reload()
    }

    func deleteScene(_ scene: HomeScene) {
        guard let ctx = modelContext else { return }
        ctx.delete(scene)
        try? ctx.save()
        reload()
    }

    func runScene(_ scene: HomeScene) {
        for action in scene.actions {
            guard let device = devices.first(where: { $0.id == action.deviceID }) else { continue }
            device.isOn = action.isOn
            if let b = action.brightness { device.brightness = b }
            if let c = action.color {
                device.colorRed = c.0; device.colorGreen = c.1; device.colorBlue = c.2
            }
            if let t = action.temperature { device.temperature = t }
            Task { await ProtocolBridge.shared.send(device: device) }
        }
        guard let ctx = modelContext else { return }
        try? ctx.save()
        reload()
    }

    // MARK: - Discovery
    func scanForDevices() {
        guard !isScanning else { return }
        isScanning = true
        lastError = nil
        Task {
            await DeviceDiscovery.shared.scan { [weak self] found in
                Task { @MainActor in
                    guard let self else { return }
                    var added = 0
                    for device in found where !self.devices.contains(where: {
                        $0.host == device.host && $0.port == device.port
                    }) {
                        self.addDevice(device)
                        added += 1
                    }
                    if found.isEmpty {
                        self.lastError = "No se encontraron dispositivos en la red local."
                    } else if added == 0 {
                        self.lastError = "Todos los dispositivos encontrados ya estaban añadidos."
                    }
                }
            }
            self.isScanning = false
        }
    }

    func devices(in room: String) -> [Device] {
        devices.filter { $0.roomName == room }
    }

    func devices(of type: DeviceType) -> [Device] {
        devices.filter { $0.type == type }
    }
}