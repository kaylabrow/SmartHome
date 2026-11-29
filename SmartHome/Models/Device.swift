import Foundation
import SwiftData
import SwiftUI

enum DeviceType: String, Codable, CaseIterable, Identifiable, Hashable {
    case light = "Luz"
    case switchDevice = "Interruptor"
    case dimmer = "Regulador"
    case rgbLight = "Luz RGB"
    case plug = "Enchufe"
    case thermostat = "Termostato"
    case sensor = "Sensor"
    case camera = "Cámara"
    case curtain = "Cortina"
    case fan = "Ventilador"
    case lock = "Cerradura"
    case unknown = "Desconocido"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .light, .rgbLight, .dimmer: return "lightbulb.fill"
        case .switchDevice: return "switch.2"
        case .plug: return "powerplug.fill"
        case .thermostat: return "thermometer"
        case .sensor: return "sensor.tag.radiowaves.forward.fill"
        case .camera: return "video.fill"
        case .curtain: return "curtains.closed"
        case .fan: return "fan.fill"
        case .lock: return "lock.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .light, .rgbLight, .dimmer: return .yellow
        case .switchDevice: return .blue
        case .plug: return .green
        case .thermostat: return .orange
        case .sensor: return .purple
        case .camera: return .gray
        case .curtain: return .brown
        case .fan: return .cyan
        case .lock: return .red
        case .unknown: return .secondary
        }
    }
}

enum DeviceProtocol: String, Codable, CaseIterable, Identifiable, Hashable {
    case homeKit = "HomeKit"
    case tuya = "Tuya / SmartLife"
    case mqtt = "MQTT"
    case shelly = "Shelly"
    case tasmota = "Tasmota"
    case esphome = "ESPHome"
    case http = "HTTP / REST"
    case bluetooth = "Bluetooth LE"
    case zigbee = "Zigbee (via hub)"
    case matter = "Matter"
    case unknown = "Desconocido"

    var id: String { rawValue }
}

enum DeviceState: Codable, Equatable {
    case on(Bool)
    case brightness(Int)        // 0...100
    case color(red: Double, green: Double, blue: Double, brightness: Int)
    case temperature(Double)
    case position(Int)           // 0...100 for curtains
    case locked(Bool)
    case sensor(value: Double, unit: String)
    case offline

    var isOn: Bool {
        switch self {
        case .on(let v): return v
        case .brightness(let b): return b > 0
        case .color(_, _, _, let b): return b > 0
        default: return false
        }
    }
}

@Model
final class Device {
    var id: UUID
    var name: String
    var type: DeviceType
    var protocolType: DeviceProtocol
    var roomName: String
    var host: String
    var port: Int
    var topic: String
    var httpPath: String
    var isOn: Bool
    var brightness: Int
    var colorRed: Double
    var colorGreen: Double
    var colorBlue: Double
    var temperature: Double
    var position: Int
    var isLocked: Bool
    var isOnline: Bool
    var lastSeen: Date
    var icon: String
    var addedAt: Date
    var notes: String

    init(name: String,
         type: DeviceType = .unknown,
         protocolType: DeviceProtocol = .unknown,
         roomName: String = "Sin habitación",
         host: String = "",
         port: Int = 0,
         topic: String = "",
         httpPath: String = "",
         isOn: Bool = false,
         brightness: Int = 100,
         colorRed: Double = 1.0,
         colorGreen: Double = 1.0,
         colorBlue: Double = 1.0,
         temperature: Double = 22.0,
         position: Int = 0,
         isLocked: Bool = false,
         isOnline: Bool = true,
         notes: String = "") {
        self.id = UUID()
        self.name = name
        self.type = type
        self.protocolType = protocolType
        self.roomName = roomName
        self.host = host
        self.port = port
        self.topic = topic
        self.httpPath = httpPath
        self.isOn = isOn
        self.brightness = brightness
        self.colorRed = colorRed
        self.colorGreen = colorGreen
        self.colorBlue = colorBlue
        self.temperature = temperature
        self.position = position
        self.isLocked = isLocked
        self.isOnline = isOnline
        self.lastSeen = Date()
        self.icon = type.icon
        self.addedAt = Date()
        self.notes = notes
    }
}

@Model
final class Room {
    var id: UUID
    var name: String
    var icon: String
    var colorHex: String
    var order: Int

    init(name: String, icon: String = "house.fill", colorHex: String = "#007AFF", order: Int = 0) {
        self.id = UUID()
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
        self.order = order
    }
}

@Model
final class HomeScene {
    var id: UUID
    var name: String
    var icon: String
    var actionsData: Data
    var createdAt: Date

    init(name: String, icon: String = "sparkles", actions: [SceneAction] = []) {
        self.id = UUID()
        self.name = name
        self.icon = icon
        self.actionsData = (try? JSONEncoder().encode(actions)) ?? Data()
        self.createdAt = Date()
    }

    var actions: [SceneAction] {
        get { (try? JSONDecoder().decode([SceneAction].self, from: actionsData)) ?? [] }
        set { actionsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

struct SceneAction: Codable, Identifiable {
    var id: UUID = UUID()
    var deviceID: UUID
    var deviceName: String
    var isOn: Bool
    var brightness: Int?
    var color: (Double, Double, Double)?
    var temperature: Double?

    enum CodingKeys: String, CodingKey {
        case id, deviceID, deviceName, isOn, brightness, colorR, colorG, colorB, temperature
    }

    init(deviceID: UUID, deviceName: String, isOn: Bool, brightness: Int? = nil,
         color: (Double, Double, Double)? = nil, temperature: Double? = nil) {
        self.id = UUID()
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.isOn = isOn
        self.brightness = brightness
        self.color = color
        self.temperature = temperature
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        deviceID = try c.decode(UUID.self, forKey: .deviceID)
        deviceName = try c.decode(String.self, forKey: .deviceName)
        isOn = try c.decode(Bool.self, forKey: .isOn)
        brightness = try c.decodeIfPresent(Int.self, forKey: .brightness)
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature)
        if let r = try c.decodeIfPresent(Double.self, forKey: .colorR),
           let g = try c.decodeIfPresent(Double.self, forKey: .colorG),
           let b = try c.decodeIfPresent(Double.self, forKey: .colorB) {
            color = (r, g, b)
        } else {
            color = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(deviceID, forKey: .deviceID)
        try c.encode(deviceName, forKey: .deviceName)
        try c.encode(isOn, forKey: .isOn)
        try c.encodeIfPresent(brightness, forKey: .brightness)
        try c.encodeIfPresent(temperature, forKey: .temperature)
        if let color {
            try c.encode(color.0, forKey: .colorR)
            try c.encode(color.1, forKey: .colorG)
            try c.encode(color.2, forKey: .colorB)
        }
    }
}

@Model
final class Automation {
    var id: UUID
    var name: String
    var isEnabled: Bool
    var triggerType: String
    var triggerValue: String
    var actionDeviceID: UUID?
    var actionDeviceName: String
    var actionIsOn: Bool
    var createdAt: Date

    init(name: String, triggerType: String = "schedule", triggerValue: String = "",
         actionDeviceID: UUID? = nil, actionDeviceName: String = "", actionIsOn: Bool = true) {
        self.id = UUID()
        self.name = name
        self.isEnabled = true
        self.triggerType = triggerType
        self.triggerValue = triggerValue
        self.actionDeviceID = actionDeviceID
        self.actionDeviceName = actionDeviceName
        self.actionIsOn = actionIsOn
        self.createdAt = Date()
    }
}