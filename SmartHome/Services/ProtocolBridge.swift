import Foundation

/// Envía comandos a los dispositivos físicos según su protocolo.
/// Todas las llamadas de red son best-effort y se ejecutan fuera del hilo principal.
actor ProtocolBridge {
    static let shared = ProtocolBridge()

    func send(device: Device) async {
        switch device.protocolType {
        case .http:
            await sendGenericHTTP(device)
        case .shelly:
            await sendShelly(device)
        case .tasmota:
            await sendTasmota(device)
        case .esphome:
            await sendESPHome(device)
        case .mqtt:
            await sendMQTT(device)
        case .tuya:
            await TuyaCloudService.shared.send(device: device)
        case .homeKit, .matter:
            await HomeKitService.shared.sync(device: device)
        case .bluetooth:
            await BluetoothService.shared.send(device: device)
        case .zigbee, .unknown:
            break
        }
    }

    // MARK: - HTTP genérico / REST

    private func sendGenericHTTP(_ device: Device) async {
        guard !device.host.isEmpty else { return }
        let path = normalizedPath(device.httpPath, fallback: "/api/device")
        guard let url = makeURL(host: device.host,
                                port: device.port > 0 ? device.port : 80,
                                pathWithQuery: path) else { return }
        let body = try? JSONSerialization.data(withJSONObject: statePayload(device))
        _ = await request(url, method: "PUT", body: body, contentType: "application/json")
    }

    // MARK: - Shelly (Gen1 y Gen2)

    private func sendShelly(_ device: Device) async {
        guard !device.host.isEmpty else { return }
        let port = device.port > 0 ? device.port : 80
        let isLight = device.type == .light || device.type == .rgbLight || device.type == .dimmer
        let (r, g, b) = color255(device)

        let gen2: String
        if device.type == .rgbLight {
            gen2 = "/rpc/RGBW.Set?id=0&on=\(device.isOn)&red=\(r)&green=\(g)&blue=\(b)&brightness=\(device.brightness)"
        } else if isLight {
            gen2 = "/rpc/Light.Set?id=0&on=\(device.isOn)&brightness=\(device.brightness)"
        } else {
            gen2 = "/rpc/Switch.Set?id=0&on=\(device.isOn)"
        }
        if let url = makeURL(host: device.host, port: port, pathWithQuery: gen2),
           let status = await request(url, method: "GET", body: nil, contentType: nil),
           (200...299).contains(status) {
            return
        }

        let gen1: String
        if device.type == .rgbLight {
            gen1 = "/color/0?turn=\(device.isOn ? "on" : "off")&mode=color&red=\(r)&green=\(g)&blue=\(b)&brightness=\(device.brightness)"
        } else if isLight {
            gen1 = "/light/0?turn=\(device.isOn ? "on" : "off")&brightness=\(device.brightness)"
        } else {
            gen1 = "/relay/0?turn=\(device.isOn ? "on" : "off")"
        }
        if let url = makeURL(host: device.host, port: port, pathWithQuery: gen1) {
            _ = await request(url, method: "GET", body: nil, contentType: nil)
        }
    }

    // MARK: - Tasmota

    private func sendTasmota(_ device: Device) async {
        guard !device.host.isEmpty else { return }
        let port = device.port > 0 ? device.port : 80
        let isLight = device.type == .light || device.type == .rgbLight || device.type == .dimmer

        var commands = [device.isOn ? "Power On" : "Power Off"]
        if isLight, device.isOn {
            commands.append("Dimmer \(device.brightness)")
            if device.type == .rgbLight {
                let (r, g, b) = color255(device)
                commands.append(String(format: "Color %02X%02X%02X", r, g, b))
            }
        }

        for command in commands {
            var components = URLComponents()
            components.scheme = "http"
            components.host = device.host
            components.port = port
            components.path = "/cm"
            components.queryItems = [URLQueryItem(name: "cmnd", value: command)]
            guard let url = components.url else { continue }
            _ = await request(url, method: "GET", body: nil, contentType: nil)
        }
    }

    // MARK: - ESPHome (REST API del servidor web)

    private func sendESPHome(_ device: Device) async {
        guard !device.host.isEmpty else { return }
        let port = device.port > 0 ? device.port : 80
        let entity = device.topic.isEmpty ? slug(device.name) : device.topic
        let isLight = device.type == .light || device.type == .rgbLight || device.type == .dimmer
        let component = isLight ? "light" : "switch"
        let action = device.isOn ? "turn_on" : "turn_off"

        var items: [URLQueryItem] = []
        if isLight, device.isOn {
            items.append(URLQueryItem(name: "brightness", value: String(format: "%.2f", Double(device.brightness) / 100.0)))
            if device.type == .rgbLight {
                items.append(URLQueryItem(name: "r", value: String(format: "%.2f", device.colorRed)))
                items.append(URLQueryItem(name: "g", value: String(format: "%.2f", device.colorGreen)))
                items.append(URLQueryItem(name: "b", value: String(format: "%.2f", device.colorBlue)))
            }
        }

        var components = URLComponents()
        components.scheme = "http"
        components.host = device.host
        components.port = port
        components.path = "/\(component)/\(entity)/\(action)"
        components.queryItems = items.isEmpty ? nil : items
        guard let url = components.url else { return }
        _ = await request(url, method: "POST", body: Data(), contentType: nil)
    }

    // MARK: - MQTT

    private func sendMQTT(_ device: Device) async {
        guard !device.topic.isEmpty else { return }
        let defaults = UserDefaults.standard
        let configuredHost = defaults.mqttHost
        let host = configuredHost.isEmpty ? device.host : configuredHost
        guard !host.isEmpty else { return }

        let port: UInt16
        if configuredHost.isEmpty {
            port = device.port > 0 ? UInt16(clamping: device.port) : 1883
        } else {
            port = defaults.mqttPort
        }

        let configuration = MQTTClient.Configuration(host: host,
                                                     port: port,
                                                     username: defaults.mqttUsername,
                                                     password: defaults.mqttPassword,
                                                     useTLS: defaults.mqttUseTLS)
        let payload = mqttPayload(device)
        do {
            try await MQTTClient.publish(configuration: configuration,
                                         topic: device.topic,
                                         payload: payload)
        } catch {
            print("MQTT publish error: \(error.localizedDescription)")
        }
    }

    private func mqttPayload(_ device: Device) -> String {
        let (r, g, b) = color255(device)
        let payload: [String: Any] = [
            "id": device.id.uuidString,
            "name": device.name,
            "state": device.isOn ? "ON" : "OFF",
            "power": device.isOn,
            "brightness": device.brightness,
            "color": ["r": r, "g": g, "b": b],
            "temperature": device.temperature,
            "position": device.position,
            "locked": device.isLocked
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let string = String(data: data, encoding: .utf8) else {
            return device.isOn ? "ON" : "OFF"
        }
        return string
    }

    // MARK: - Utilidades

    private func statePayload(_ device: Device) -> [String: Any] {
        let (r, g, b) = color255(device)
        return [
            "id": device.id.uuidString,
            "name": device.name,
            "type": device.type.rawValue,
            "protocol": device.protocolType.rawValue,
            "isOn": device.isOn,
            "brightness": device.brightness,
            "color": ["r": r, "g": g, "b": b],
            "temperature": device.temperature,
            "position": device.position,
            "locked": device.isLocked
        ]
    }

    private func color255(_ device: Device) -> (Int, Int, Int) {
        (
            Int((max(0, min(1, device.colorRed)) * 255).rounded()),
            Int((max(0, min(1, device.colorGreen)) * 255).rounded()),
            Int((max(0, min(1, device.colorBlue)) * 255).rounded())
        )
    }

    private func normalizedPath(_ path: String, fallback: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        return trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
    }

    private func slug(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        var result = ""
        for scalar in name.lowercased().unicodeScalars {
            result.append(allowed.contains(scalar) ? Character(scalar) : "_")
        }
        return result
    }

    private func makeURL(host: String, port: Int, pathWithQuery: String) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = port

        guard let questionMark = pathWithQuery.firstIndex(of: "?") else {
            components.path = pathWithQuery
            return components.url
        }

        components.path = String(pathWithQuery[..<questionMark])
        components.percentEncodedQuery = String(pathWithQuery[pathWithQuery.index(after: questionMark)...])
        return components.url
    }

    @discardableResult
    private func request(_ url: URL,
                         method: String,
                         body: Data?,
                         contentType: String?) async -> Int? {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 4
        if let body {
            request.httpBody = body
        }
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if !(200...399).contains(status) {
                print("HTTP \(status) for \(url.absoluteString)")
            }
            return status
        } catch {
            print("HTTP error for \(url.absoluteString): \(error.localizedDescription)")
            return nil
        }
    }
}
