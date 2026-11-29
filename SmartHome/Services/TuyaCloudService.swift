import Foundation
import CryptoKit

/// Control de dispositivos Tuya / SmartLife a través de la API Cloud oficial.
///
/// Requiere crear un proyecto en https://iot.tuya.com y vincular la cuenta de
/// SmartLife/Tuya. Las credenciales se guardan en Ajustes.
///
/// En cada dispositivo Tuya, el campo "Topic / ID" debe contener el Device ID
/// (también se acepta el formato "deviceId|localKey"; se usa solo el ID).
actor TuyaCloudService {
    static let shared = TuyaCloudService()

    struct Credentials {
        let clientID: String
        let secret: String
        let host: String
    }

    private struct FunctionSpec {
        let code: String
        let type: String
        var min: Double = 0
        var max: Double = 100
        var scale: Int = 0
    }

    private enum TuyaError: LocalizedError {
        case missingCredentials
        case invalidURL
        case http(Int)
        case api(code: Int, message: String)
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case .missingCredentials: return "Faltan credenciales de Tuya Cloud"
            case .invalidURL: return "URL de Tuya no válida"
            case .http(let status): return "Tuya HTTP \(status)"
            case .api(let code, let message): return "Tuya \(code): \(message)"
            case .invalidResponse: return "Respuesta de Tuya no válida"
            }
        }
    }

    private var cachedToken: String?
    private var tokenExpiry: Date?
    private var specsCache: [String: (specs: [FunctionSpec], date: Date)] = [:]

    // MARK: - API pública

    func send(device: Device) async {
        guard let credentials = credentials else { return }
        let rawID = device.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let deviceID = rawID.split(separator: "|").first.map(String.init) ?? rawID
        guard !deviceID.isEmpty else { return }

        let specs = await functionSpecs(deviceID: deviceID, credentials: credentials)
        let commands = makeCommands(for: device, specs: specs)
        for command in commands {
            do {
                try await sendCommand(deviceID: deviceID, command: command, credentials: credentials)
            } catch {
                print("Tuya command error (\(command["code"] ?? "")): \(error.localizedDescription)")
            }
        }
    }

    /// Comprueba que las credenciales guardadas son válidas.
    func testConnection() async -> Bool {
        guard let credentials = credentials else { return false }
        do {
            _ = try await accessToken(credentials: credentials, forceRefresh: true)
            return true
        } catch {
            print("Tuya test error: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Credenciales

    private var credentials: Credentials? {
        let defaults = UserDefaults.standard
        let clientID = (defaults.string(forKey: SettingsKeys.tuyaClientID) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = (defaults.string(forKey: SettingsKeys.tuyaClientSecret) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty, !secret.isEmpty else { return nil }

        let region = (defaults.string(forKey: SettingsKeys.tuyaRegion) ?? "us").lowercased()
        let host: String
        switch region {
        case "eu": host = "openapi.tuyaeu.com"
        case "cn": host = "openapi.tuyacn.com"
        case "in": host = "openapi.tuyain.com"
        case "sg": host = "openapi-sg.iotbing.com"
        case "us-e": host = "openapi-ueaz.tuyaus.com"
        case "eu-w": host = "openapi-weaz.tuyaeu.com"
        default: host = "openapi.tuyaus.com"
        }
        return Credentials(clientID: clientID, secret: secret, host: host)
    }

    // MARK: - Token

    private func accessToken(credentials: Credentials, forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh,
           let token = cachedToken,
           let expiry = tokenExpiry,
           Date() < expiry {
            return token
        }

        let response = try await signedRequest(
            credentials: credentials,
            token: nil,
            method: "GET",
            path: "/v1.0/token",
            query: [URLQueryItem(name: "grant_type", value: "1")],
            body: nil
        )
        guard let result = response["result"] as? [String: Any],
              let token = result["access_token"] as? String else {
            throw TuyaError.invalidResponse
        }
        let expires = (result["expire_time"] as? NSNumber)?.doubleValue ?? 7200
        cachedToken = token
        tokenExpiry = Date().addingTimeInterval(max(60, expires - 120))
        return token
    }

    // MARK: - Peticiones firmadas

    private func signedRequest(credentials: Credentials,
                               token: String?,
                               method: String,
                               path: String,
                               query: [URLQueryItem] = [],
                               body: Data?) async throws -> [String: Any] {
        let sortedQuery = query.sorted { $0.name < $1.name }
        let unsignedQuery = sortedQuery.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
        let pathForSigning = unsignedQuery.isEmpty ? path : "\(path)?\(unsignedQuery)"

        var components = URLComponents()
        components.scheme = "https"
        components.host = credentials.host
        components.path = path
        if !sortedQuery.isEmpty { components.queryItems = sortedQuery }
        guard let url = components.url else { throw TuyaError.invalidURL }

        let timestamp = String(Int(Date().timeIntervalSince1970 * 1000))
        let bodyData = body ?? Data()

        var headers: [String: String] = [
            "client_id": credentials.clientID,
            "t": timestamp,
            "sign_method": "HMAC-SHA256",
            "mode": "cors"
        ]
        if let token { headers["access_token"] = token }

        var signatureHeaders = ""
        if method != "GET" {
            headers["Content-type"] = "application/json"
            // Tuya firma el nombre y valor de las cabeceras incluidas en Signature-Headers.
            headers["Signature-Headers"] = "Content-type"
            signatureHeaders = "Content-type:application/json\n"
        }

        let contentHash = Self.sha256Hex(bodyData)
        let payload = credentials.clientID
            + (token ?? "")
            + timestamp
            + method + "\n"
            + contentHash + "\n"
            + signatureHeaders + "\n"
            + pathForSigning
        let signature = Self.hmacHex(payload, secret: credentials.secret)

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.setValue(signature, forHTTPHeaderField: "sign")
        if method != "GET" { request.httpBody = bodyData }

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw TuyaError.http(status) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TuyaError.invalidResponse
        }
        guard (json["success"] as? Bool) == true else {
            let code = (json["code"] as? NSNumber)?.intValue ?? -1
            let message = (json["msg"] as? String) ?? "Error desconocido"
            throw TuyaError.api(code: code, message: message)
        }
        return json
    }

    private func sendCommand(deviceID: String,
                             command: [String: Any],
                             credentials: Credentials) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["commands": [command]])
        let path = "/v1.0/devices/\(deviceID)/commands"
        do {
            let token = try await accessToken(credentials: credentials)
            _ = try await signedRequest(credentials: credentials,
                                        token: token,
                                        method: "POST",
                                        path: path,
                                        body: body)
        } catch {
            // El token puede haber caducado o haber sido revocado.
            let token = try await accessToken(credentials: credentials, forceRefresh: true)
            _ = try await signedRequest(credentials: credentials,
                                        token: token,
                                        method: "POST",
                                        path: path,
                                        body: body)
        }
    }

    // MARK: - Especificaciones del dispositivo

    private func functionSpecs(deviceID: String, credentials: Credentials) async -> [FunctionSpec] {
        if let cached = specsCache[deviceID],
           Date().timeIntervalSince(cached.date) < 600 {
            return cached.specs
        }

        do {
            let token = try await accessToken(credentials: credentials)
            let response = try await signedRequest(credentials: credentials,
                                                   token: token,
                                                   method: "GET",
                                                   path: "/v1.0/devices/\(deviceID)/specifications",
                                                   body: nil)
            guard let result = response["result"] as? [String: Any],
                  let functions = result["functions"] as? [[String: Any]] else {
                return []
            }
            let specs = functions.compactMap(Self.parseFunction)
            specsCache[deviceID] = (specs, Date())
            return specs
        } catch {
            print("Tuya specs error: \(error.localizedDescription)")
            return []
        }
    }

    private static func parseFunction(_ dictionary: [String: Any]) -> FunctionSpec? {
        guard let code = dictionary["code"] as? String,
              let type = dictionary["type"] as? String else { return nil }

        var spec = FunctionSpec(code: code, type: type)
        if let valuesString = dictionary["values"] as? String,
           let data = valuesString.data(using: .utf8),
           let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let min = (values["min"] as? NSNumber)?.doubleValue { spec.min = min }
            if let max = (values["max"] as? NSNumber)?.doubleValue { spec.max = max }
            if let scale = (values["scale"] as? NSNumber)?.intValue { spec.scale = scale }
        } else if let values = dictionary["values"] as? [String: Any] {
            if let min = (values["min"] as? NSNumber)?.doubleValue { spec.min = min }
            if let max = (values["max"] as? NSNumber)?.doubleValue { spec.max = max }
            if let scale = (values["scale"] as? NSNumber)?.intValue { spec.scale = scale }
        }
        return spec
    }

    // MARK: - Mapeo de estado -> comandos Tuya

    private func makeCommands(for device: Device, specs: [FunctionSpec]) -> [[String: Any]] {
        let isBoolean: (FunctionSpec) -> Bool = {
            $0.type.caseInsensitiveCompare("Boolean") == .orderedSame
        }

        let switchSpec = specs.first {
            isBoolean($0) && ($0.code == "switch_led" || $0.code.hasPrefix("switch"))
        }
        let switchCode = switchSpec?.code ?? defaultSwitchCode(for: device.type)

        var commands: [[String: Any]] = []

        switch device.type {
        case .light, .rgbLight, .dimmer:
            commands.append(["code": switchCode, "value": device.isOn])
            if device.isOn,
               let brightness = specs.first(where: { $0.code.hasPrefix("bright_value") }) {
                commands.append(["code": brightness.code,
                                 "value": scaleBrightness(device.brightness, spec: brightness)])
            }
            if device.isOn, device.type == .rgbLight,
               let color = specs.first(where: { $0.code.hasPrefix("colour_data") }) {
                commands.append(["code": color.code,
                                 "value": colorValue(device: device, spec: color)])
            }

        case .plug, .switchDevice, .fan:
            commands.append(["code": switchCode, "value": device.isOn])

        case .thermostat:
            if let temperature = specs.first(where: { $0.code.hasPrefix("temp_set") }) {
                let value = Int((device.temperature * pow(10, Double(temperature.scale))).rounded())
                let clamped = min(max(Double(value), temperature.min), temperature.max)
                commands.append(["code": temperature.code, "value": Int(clamped)])
            }

        case .curtain:
            if let percent = specs.first(where: {
                $0.code.hasPrefix("percent_control") || $0.code.hasPrefix("position")
            }) {
                commands.append(["code": percent.code, "value": device.position])
            }

        case .lock:
            if let lock = specs.first(where: {
                isBoolean($0) && $0.code.lowercased().contains("lock")
            }) {
                commands.append(["code": lock.code, "value": device.isLocked])
            }

        case .sensor, .camera, .unknown:
            break
        }

        return commands
    }

    private func defaultSwitchCode(for type: DeviceType) -> String {
        switch type {
        case .light, .rgbLight, .dimmer: return "switch_led"
        default: return "switch_1"
        }
    }

    private func scaleBrightness(_ brightness: Int, spec: FunctionSpec) -> Int {
        let fraction = Double(max(0, min(100, brightness))) / 100.0
        let value = spec.min + (spec.max - spec.min) * fraction
        return Int(value.rounded())
    }

    private func colorValue(device: Device, spec: FunctionSpec) -> Any {
        let hsv = Self.hsv(red: device.colorRed, green: device.colorGreen, blue: device.colorBlue)
        if spec.code.hasSuffix("_v2") {
            let object: [String: Any] = ["h": hsv.h, "s": hsv.s, "v": hsv.v]
            if let data = try? JSONSerialization.data(withJSONObject: object),
               let string = String(data: data, encoding: .utf8) {
                return string
            }
        }
        return String(format: "%04x%04x%04x", UInt32(hsv.h), UInt32(hsv.s), UInt32(hsv.v))
    }

    private static func hsv(red: Double, green: Double, blue: Double) -> (h: Int, s: Int, v: Int) {
        let maxValue = max(red, green, blue)
        let minValue = min(red, green, blue)
        let delta = maxValue - minValue

        var hue: Double = 0
        if delta > 0.0001 {
            if maxValue == red {
                hue = (green - blue) / delta
            } else if maxValue == green {
                hue = 2 + (blue - red) / delta
            } else {
                hue = 4 + (red - green) / delta
            }
            hue *= 60
            if hue < 0 { hue += 360 }
        }
        let saturation = maxValue <= 0 ? 0 : delta / maxValue
        return (Int(hue.rounded()) % 360,
                Int((saturation * 1000).rounded()),
                Int((maxValue * 1000).rounded()))
    }

    // MARK: - Criptografía

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func hmacHex(_ payload: String, secret: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let signature = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: key)
        return signature.map { String(format: "%02X", $0) }.joined()
    }
}
