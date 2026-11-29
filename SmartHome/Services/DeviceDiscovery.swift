import Foundation
import Network
import Darwin

/// Descubre dispositivos domóticos en la red local mediante Bonjour/mDNS y
/// sondeo HTTP de gateways habituales.
actor DeviceDiscovery {
    static let shared = DeviceDiscovery()

    struct FoundDevice {
        var name: String
        var type: DeviceType
        var protocolType: DeviceProtocol
        var host: String
        var port: Int
        var roomName: String = "Sin habitación"
    }

    func scan(onFound: @escaping ([Device]) -> Void) async {
        var found: [FoundDevice] = []

        let services = ["_hap._tcp", "_http._tcp", "_mqtt._tcp", "_shelly._tcp",
                        "_tasmota._tcp", "_esphomelib._tcp"]
        for service in services {
            found.append(contentsOf: await browse(service: service, domain: "local."))
        }

        var devices: [Device] = []
        for item in found {
            devices.append(Device(
                name: item.name.isEmpty ? "\(item.protocolType.rawValue) \(item.host)" : item.name,
                type: item.type,
                protocolType: item.protocolType,
                roomName: item.roomName,
                host: item.host,
                port: item.port,
                isOnline: true
            ))
        }

        await probeCommonGateways(into: &devices)
        await probeSubnet(into: &devices)
        await MainActor.run { onFound(devices) }
    }

    // MARK: - Bonjour

    private func browse(service: String, domain: String) async -> [FoundDevice] {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.quino.smarthome.discovery.\(service)")
            let collector = Collector()
            let browser = NWBrowser(for: .bonjour(type: service, domain: domain), using: .tcp)

            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    guard case let .service(name, _, _, _) = result.endpoint else { continue }

                    let connection = NWConnection(to: result.endpoint, using: .tcp)
                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            if let endpoint = connection.currentPath?.remoteEndpoint,
                               case let .hostPort(host, port) = endpoint {
                                var hostString = "\(host)"
                                if let percent = hostString.firstIndex(of: "%") {
                                    hostString = String(hostString[..<percent])
                                }
                                collector.add(FoundDevice(
                                    name: name,
                                    type: .unknown,
                                    protocolType: protocolFor(service: service),
                                    host: hostString,
                                    port: Int(port.rawValue)
                                ))
                            }
                            connection.cancel()
                        case .failed, .cancelled:
                            connection.cancel()
                        default:
                            break
                        }
                    }
                    connection.start(queue: queue)
                }
            }

            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 5) {
                browser.cancel()
                continuation.resume(returning: collector.all())
            }
        }
    }

    // MARK: - Sondeo de gateways

    private func probeCommonGateways(into devices: inout [Device]) async {
        let candidates = ["192.168.1.1", "192.168.0.1", "192.168.1.100", "192.168.1.50"]
        for ip in candidates {
            guard let url = URL(string: "http://\(ip)") else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 1.5
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse,
                   (200...399).contains(http.statusCode),
                   !devices.contains(where: { $0.host == ip }) {
                    devices.append(Device(name: "Gateway \(ip)",
                                          type: .unknown,
                                          protocolType: .http,
                                          host: ip,
                                          port: 80))
                }
            } catch {
                // Un gateway que no responde no es un error para el escaneo.
            }
        }
    }

    // MARK: - Sondeo de la subred local

    private func probeSubnet(into devices: inout [Device]) async {
        let bases = localSubnetPrefix().map { [$0] } ?? ["192.168.0", "192.168.1", "10.0.0"]
        for base in bases {
            await withTaskGroup(of: (String, Bool).self) { group in
                var running = 0
                let maxConcurrent = 32
                for i in 1...254 {
                    if running >= maxConcurrent {
                        if let result = await group.next() {
                            running -= 1
                            handleProbeResult(result, base: base, devices: &devices)
                        }
                    }
                    let ip = "\(base).\(i)"
                    group.addTask {
                        let ok = await self.httpResponds(ip: ip)
                        return (ip, ok)
                    }
                    running += 1
                }
                for await result in group {
                    handleProbeResult(result, base: base, devices: &devices)
                }
            }
        }
    }

    private func handleProbeResult(_ result: (String, Bool), base: String, devices: inout [Device]) {
        let (ip, ok) = result
        guard ok, !devices.contains(where: { $0.host == ip }) else { return }
        devices.append(Device(name: "Dispositivo \(ip)",
                              type: .unknown,
                              protocolType: .http,
                              host: ip,
                              port: 80))
    }

    private func httpResponds(ip: String) async -> Bool {
        guard let url = URL(string: "http://\(ip)") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.2
        request.httpMethod = "GET"
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                return (200...399).contains(http.statusCode)
            }
            return false
        } catch {
            return false
        }
    }

    private func localSubnetPrefix() -> String? {
        // Obtiene la IP IPv4 de la interfaz Wi-Fi (en0) y devuelve los 3 primeros octetos.
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let interface = current.pointee
            let family = interface.ifa_addr.pointee.sa_family
            if family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                                    &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostname)
                        let parts = ip.split(separator: ".")
                        if parts.count == 4 {
                            return parts[0...2].joined(separator: ".")
                        }
                    }
                }
            }
            ptr = interface.ifa_next
        }
        return nil
    }
}

// MARK: - Utilidades

private func protocolFor(service: String) -> DeviceProtocol {
    switch service {
    case "_hap._tcp": return .homeKit
    case "_shelly._tcp": return .shelly
    case "_tasmota._tcp": return .tasmota
    case "_esphomelib._tcp": return .esphome
    case "_mqtt._tcp": return .mqtt
    default: return .http
    }
}

private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [DeviceDiscovery.FoundDevice] = []

    func add(_ item: DeviceDiscovery.FoundDevice) {
        lock.lock()
        defer { lock.unlock() }
        let exists = items.contains { $0.host == item.host && $0.port == item.port }
        if !exists {
            items.append(item)
        }
    }

    func all() -> [DeviceDiscovery.FoundDevice] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}
