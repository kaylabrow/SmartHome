import Foundation
import Network

/// Cliente MQTT 3.1.1 mínimo (QoS 0) implementado con Network.framework.
/// No requiere dependencias externas y sirve para publicar comandos en brokers
/// locales (Mosquitto, EMQX, Home Assistant, Tasmota, Zigbee2MQTT, etc.).
enum MQTTClient {

    struct Configuration {
        var host: String
        var port: UInt16
        var username: String?
        var password: String?
        var useTLS: Bool
        var clientID: String = "SmartHome-\(UUID().uuidString.prefix(8))"
    }

    enum MQTTError: LocalizedError {
        case invalidHost
        case connection(String)
        case timedOut
        case protocolError(String)

        var errorDescription: String? {
            switch self {
            case .invalidHost: return "Host MQTT no válido"
            case .connection(let message): return "Error de conexión MQTT: \(message)"
            case .timedOut: return "Tiempo de espera MQTT agotado"
            case .protocolError(let message): return "Error MQTT: \(message)"
            }
        }
    }

    /// Publica un mensaje y cierra la conexión. Pensado para comandos puntuales.
    static func publish(configuration: Configuration,
                        topic: String,
                        payload: String,
                        retain: Bool = false) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .utility).async {
                do {
                    try publishBlocking(configuration: configuration,
                                        topic: topic,
                                        payload: payload,
                                        retain: retain)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Implementación bloqueante (se ejecuta fuera del hilo principal)

    private static func publishBlocking(configuration: Configuration,
                                        topic: String,
                                        payload: String,
                                        retain: Bool) throws {
        let host = configuration.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { throw MQTTError.invalidHost }
        guard let port = NWEndpoint.Port(rawValue: configuration.port) else {
            throw MQTTError.invalidHost
        }

        let callbackQueue = DispatchQueue(label: "com.quino.smarthome.mqtt.callback")
        let parameters: NWParameters
        if configuration.useTLS {
            parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())
        } else {
            parameters = .tcp
        }

        let connection = NWConnection(host: NWEndpoint.Host(host),
                                      port: port,
                                      using: parameters)
        let ready = DispatchSemaphore(value: 0)
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready, .cancelled:
                ready.signal()
            case .failed:
                ready.signal()
            default:
                break
            }
        }
        connection.start(queue: callbackQueue)
        defer { connection.cancel() }

        if ready.wait(timeout: .now() + 6) == .timedOut {
            throw MQTTError.timedOut
        }
        switch connection.state {
        case .ready:
            break
        case .failed(let error):
            throw MQTTError.connection(error.localizedDescription)
        case .waiting(let error):
            throw MQTTError.connection(error.localizedDescription)
        default:
            throw MQTTError.connection("conexión no establecida")
        }

        try send(connectPacket(configuration: configuration), on: connection)
        try waitForConnAck(on: connection)

        var body = Data()
        appendUTF8(topic, to: &body)
        body.append(Data(payload.utf8))
        var publishPacket = Data([retain ? 0x31 : 0x30])
        publishPacket.append(remainingLength(body.count))
        publishPacket.append(body)
        try send(publishPacket, on: connection)

        // Desconexión limpia; si falla no es crítico.
        try? send(Data([0xE0, 0x00]), on: connection)
    }

    private static func send(_ data: Data, on connection: NWConnection) throws {
        let semaphore = DispatchSemaphore(value: 0)
        let box = ErrorBox()
        connection.send(content: data, completion: .contentProcessed { error in
            box.set(error)
            semaphore.signal()
        })
        if semaphore.wait(timeout: .now() + 6) == .timedOut {
            throw MQTTError.timedOut
        }
        if let error = box.get() {
            throw MQTTError.connection(error.localizedDescription)
        }
    }

    private static func waitForConnAck(on connection: NWConnection) throws {
        let semaphore = DispatchSemaphore(value: 0)
        let box = ReceiveBox()
        connection.receive(minimumIncompleteLength: 4, maximumLength: 1024) { data, _, _, error in
            box.set(data: data, error: error)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 6) == .timedOut {
            throw MQTTError.timedOut
        }
        if let error = box.error {
            throw MQTTError.connection(error.localizedDescription)
        }
        guard let data = box.data, data.count >= 4 else {
            throw MQTTError.protocolError("respuesta CONNACK vacía")
        }
        let start = data.startIndex
        guard data[start] == 0x20 else {
            throw MQTTError.protocolError("se esperaba CONNACK")
        }
        let returnCode = data[start + 3]
        guard returnCode == 0 else {
            throw MQTTError.protocolError("CONNACK rechazado (código \(returnCode))")
        }
    }

    // MARK: - Paquetes MQTT

    private static func connectPacket(configuration: Configuration) -> Data {
        var variable = Data()
        appendUTF8("MQTT", to: &variable)
        variable.append(4) // MQTT 3.1.1

        var flags: UInt8 = 0x02 // clean session
        if configuration.username != nil { flags |= 0x80 }
        if configuration.password != nil { flags |= 0x40 }
        variable.append(flags)
        variable.append(contentsOf: [0x00, 0x3C]) // keepalive 60 s

        appendUTF8(configuration.clientID, to: &variable)
        if let username = configuration.username { appendUTF8(username, to: &variable) }
        if let password = configuration.password { appendUTF8(password, to: &variable) }

        var packet = Data([0x10])
        packet.append(remainingLength(variable.count))
        packet.append(variable)
        return packet
    }

    private static func appendUTF8(_ string: String, to data: inout Data) {
        let bytes = Data(string.utf8)
        data.append(UInt8((bytes.count >> 8) & 0xFF))
        data.append(UInt8(bytes.count & 0xFF))
        data.append(bytes)
    }

    private static func remainingLength(_ length: Int) -> Data {
        var value = length
        var bytes = Data()
        repeat {
            var byte = UInt8(value % 128)
            value /= 128
            if value > 0 { byte |= 0x80 }
            bytes.append(byte)
        } while value > 0
        return bytes
    }
}

// MARK: - Cajas thread-safe para callbacks de Network.framework

private final class ErrorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Error?

    func set(_ error: Error?) {
        lock.lock()
        value = error
        lock.unlock()
    }

    func get() -> Error? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class ReceiveBox: @unchecked Sendable {
    private let lock = NSLock()
    private var received: Data?
    private var failure: Error?

    func set(data: Data?, error: Error?) {
        lock.lock()
        received = data
        failure = error
        lock.unlock()
    }

    var data: Data? {
        lock.lock()
        defer { lock.unlock() }
        return received
    }

    var error: Error? {
        lock.lock()
        defer { lock.unlock() }
        return failure
    }
}
