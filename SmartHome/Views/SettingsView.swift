import SwiftUI

struct SettingsView: View {
    @StateObject private var manager = DeviceManager.shared
    @StateObject private var bluetooth = BluetoothService.shared

    @AppStorage(SettingsKeys.mqttHost) private var mqttHost = ""
    @AppStorage(SettingsKeys.mqttPort) private var mqttPort = "1883"
    @AppStorage(SettingsKeys.mqttUsername) private var mqttUsername = ""
    @AppStorage(SettingsKeys.mqttPassword) private var mqttPassword = ""
    @AppStorage(SettingsKeys.mqttUseTLS) private var mqttUseTLS = false

    @AppStorage(SettingsKeys.tuyaClientID) private var tuyaClientID = ""
    @AppStorage(SettingsKeys.tuyaClientSecret) private var tuyaClientSecret = ""
    @AppStorage(SettingsKeys.tuyaRegion) private var tuyaRegion = "us"

    @State private var tuyaStatus: String?
    @State private var isTestingTuya = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Broker (IP o hostname)", text: $mqttHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Puerto", text: $mqttPort)
                        .keyboardType(.numberPad)
                    TextField("Usuario (opcional)", text: $mqttUsername)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Contraseña (opcional)", text: $mqttPassword)
                    Toggle("Usar TLS", isOn: $mqttUseTLS)
                } header: {
                    Text("MQTT")
                } footer: {
                    Text("Broker para luces, enchufes y relés MQTT. Cada dispositivo guarda su propio topic y recibe un JSON con state, brightness, color, temperature, position y locked.")
                }

                Section {
                    TextField("Tuya IoT Client ID", text: $tuyaClientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Tuya IoT Client Secret", text: $tuyaClientSecret)
                    Picker("Región", selection: $tuyaRegion) {
                        Text("América (US)").tag("us")
                        Text("Europa (EU)").tag("eu")
                        Text("China (CN)").tag("cn")
                        Text("India (IN)").tag("in")
                        Text("Singapur (SG)").tag("sg")
                    }

                    Button {
                        isTestingTuya = true
                        tuyaStatus = nil
                        Task {
                            let ok = await TuyaCloudService.shared.testConnection()
                            isTestingTuya = false
                            tuyaStatus = ok
                                ? "Credenciales válidas. Añade dispositivos con su Device ID."
                                : "No se pudo conectar. Revisa Client ID, Secret y región."
                        }
                    } label: {
                        HStack {
                            if isTestingTuya { ProgressView() }
                            Text("Probar credenciales")
                        }
                    }
                    .disabled(isTestingTuya || tuyaClientID.isEmpty || tuyaClientSecret.isEmpty)

                    if let tuyaStatus {
                        Text(tuyaStatus)
                            .font(.caption)
                            .foregroundStyle(tuyaStatus.hasPrefix("Credenciales") ? Color.green : Color.red)
                    }
                } header: {
                    Text("Tuya / SmartLife Cloud")
                } footer: {
                    Text("Crea un proyecto en iot.tuya.com, vincula tu cuenta SmartLife y copia el Client ID y Secret. Después añade cada dispositivo con su Device ID (campo Topic / ID).")
                }

                Section {
                    Button {
                        manager.scanForDevices()
                    } label: {
                        HStack {
                            if manager.isScanning { ProgressView() }
                            Text("Escanear red local (Bonjour + HTTP)")
                        }
                    }
                    .disabled(manager.isScanning)

                    if let error = manager.lastError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("Descubrimiento")
                }

                Section {
                    Button {
                        bluetooth.scan()
                    } label: {
                        HStack {
                            if bluetooth.isScanning { ProgressView() }
                            Text("Escanear dispositivos Bluetooth LE")
                        }
                    }
                    .disabled(bluetooth.isScanning)

                    if !bluetooth.isPoweredOn {
                        Text("Activa Bluetooth para escanear dispositivos BLE.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(bluetooth.discovered, id: \.identifier) { peripheral in
                        Button {
                            let name = peripheral.name ?? "BLE \(peripheral.identifier.uuidString.prefix(8))"
                            let device = Device(name: name,
                                                type: .unknown,
                                                protocolType: .bluetooth,
                                                host: peripheral.identifier.uuidString)
                            manager.addDevice(device)
                        } label: {
                            HStack {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                Text(peripheral.name ?? "Sin nombre")
                                Spacer()
                                Text("Añadir")
                                    .font(.caption)
                                    .foregroundStyle(.blue)
                            }
                        }
                    }

                    if let message = bluetooth.lastMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Bluetooth LE")
                }

                Section {
                    Text("Los accesorios HomeKit/Matter aparecen si están configurados en la app Casa del iPhone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        Task {
                            let devices = await HomeKitService.shared.discoverAccessories()
                            for device in devices {
                                manager.addDevice(device)
                            }
                        }
                    } label: {
                        Label("Importar accesorios HomeKit", systemImage: "homekit")
                    }
                } header: {
                    Text("HomeKit / Matter")
                } footer: {
                    Text("HomeKit requiere el entitlement com.apple.developer.homekit y una firma válida; una compilación sin firmar no podrá acceder a los accesorios.")
                }

                Section {
                    LabeledContent("Versión", value: "1.0")
                    LabeledContent("Dispositivos", value: "\(manager.devices.count)")
                    LabeledContent("Habitaciones", value: "\(manager.rooms.count)")
                    Text("Smart Home controla luces, enchufes, termostatos, cortinas, cerraduras, ventiladores y sensores mediante HomeKit, Matter, Tuya/SmartLife, MQTT, Shelly, Tasmota, ESPHome, HTTP/REST y Bluetooth LE.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Acerca de")
                }
            }
            .navigationTitle("Ajustes")
        }
    }
}
