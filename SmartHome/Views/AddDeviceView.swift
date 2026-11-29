import SwiftUI
import SwiftData

struct AddDeviceView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var manager = DeviceManager.shared
    @State private var name = ""
    @State private var type: DeviceType = .light
    @State private var proto: DeviceProtocol = .http
    @State private var room = "Sin habitación"
    @State private var host = ""
    @State private var port = ""
    @State private var topic = ""
    @State private var httpPath = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Básico") {
                    TextField("Nombre", text: $name)
                    Picker("Tipo", selection: $type) {
                        ForEach(DeviceType.allCases) { type in
                            Label(type.rawValue, systemImage: type.icon).tag(type)
                        }
                    }
                    Picker("Protocolo", selection: $proto) {
                        ForEach(DeviceProtocol.allCases) { protocolType in
                            Text(protocolType.rawValue).tag(protocolType)
                        }
                    }
                    Picker("Habitación", selection: $room) {
                        ForEach(manager.rooms, id: \.name) { room in
                            Text(room.name).tag(room.name)
                        }
                        Text("Sin habitación").tag("Sin habitación")
                    }
                }

                Section {
                    TextField("Host / IP", text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Puerto (opcional)", text: $port)
                        .keyboardType(.numberPad)

                    if proto == .http {
                        TextField("Ruta HTTP (ej. /api/device)", text: $httpPath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    TextField(topicPlaceholder, text: $topic)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Conexión")
                } footer: {
                    Text(protocolHint)
                }

                Section {
                    Button {
                        manager.scanForDevices()
                        dismiss()
                    } label: {
                        Label("Escanear red automáticamente", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
            }
            .navigationTitle("Nuevo dispositivo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let parsedPort = Int(port) ?? defaultPort
                        let device = Device(name: name,
                                            type: type,
                                            protocolType: proto,
                                            roomName: room,
                                            host: host.trimmingCharacters(in: .whitespacesAndNewlines),
                                            port: parsedPort,
                                            topic: topic.trimmingCharacters(in: .whitespacesAndNewlines),
                                            httpPath: httpPath.trimmingCharacters(in: .whitespacesAndNewlines))
                        manager.addDevice(device)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var topicPlaceholder: String {
        switch proto {
        case .mqtt: return "Topic MQTT (ej. casa/sala/luz/set)"
        case .tuya: return "Device ID de Tuya (o deviceId|localKey)"
        case .esphome: return "ID de entidad (opcional)"
        default: return "Topic / ID (opcional)"
        }
    }

    private var defaultPort: Int {
        switch proto {
        case .mqtt: return 1883
        case .tuya: return 0
        case .homeKit, .matter, .bluetooth: return 0
        default: return 80
        }
    }

    private var protocolHint: String {
        switch proto {
        case .http:
            return "Se enviará un PUT con JSON {isOn, brightness, color, temperature, position, locked} a http://host:puerto/ruta."
        case .mqtt:
            return "Configura el broker en Ajustes. El comando se publica como JSON en el topic indicado (QoS 0)."
        case .tuya:
            return "Para SmartLife/Tuya configura las credenciales Cloud en Ajustes e introduce aquí el Device ID."
        case .homeKit, .matter:
            return "Importa los accesorios desde Ajustes. HomeKit/Matter necesita firmar la app con un perfil válido."
        case .shelly, .tasmota, .esphome:
            return "Introduce la IP del dispositivo. El puerto por defecto es 80."
        case .bluetooth:
            return "Escanea dispositivos BLE en Ajustes para obtener su identificador; también puedes pegar el UUID aquí."
        case .zigbee:
            return "Los dispositivos Zigbee se controlan a través de su hub (MQTT, HTTP o HomeKit)."
        case .unknown:
            return "Selecciona un protocolo para enviar comandos."
        }
    }
}
