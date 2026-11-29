import Foundation

/// Claves compartidas de configuración (UserDefaults / @AppStorage).
enum SettingsKeys {
    // MQTT
    static let mqttHost = "mqtt.host"
    static let mqttPort = "mqtt.port"
    static let mqttUsername = "mqtt.username"
    static let mqttPassword = "mqtt.password"
    static let mqttUseTLS = "mqtt.tls"

    // Tuya / SmartLife Cloud
    static let tuyaClientID = "tuya.clientId"
    static let tuyaClientSecret = "tuya.clientSecret"
    static let tuyaRegion = "tuya.region"
}

extension UserDefaults {
    var mqttHost: String { string(forKey: SettingsKeys.mqttHost) ?? "" }
    var mqttPort: UInt16 { UInt16(string(forKey: SettingsKeys.mqttPort) ?? "") ?? 1883 }
    var mqttUsername: String? {
        let value = string(forKey: SettingsKeys.mqttUsername) ?? ""
        return value.isEmpty ? nil : value
    }
    var mqttPassword: String? {
        let value = string(forKey: SettingsKeys.mqttPassword) ?? ""
        return value.isEmpty ? nil : value
    }
    var mqttUseTLS: Bool { bool(forKey: SettingsKeys.mqttUseTLS) }
}
