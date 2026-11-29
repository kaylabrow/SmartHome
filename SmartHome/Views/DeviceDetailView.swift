import SwiftUI
import SwiftData
import UIKit

struct DeviceDetailView: View {
    @Bindable var device: Device
    @StateObject private var manager = DeviceManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Información") {
                HStack {
                    Image(systemName: device.type.icon).foregroundStyle(device.type.color)
                    Text(device.name).font(.headline)
                }
                LabeledContent("Tipo", value: device.type.rawValue)
                LabeledContent("Protocolo", value: device.protocolType.rawValue)
                LabeledContent("Habitación", value: device.roomName)
                LabeledContent("Estado", value: device.isOnline ? "En línea" : "Sin conexión")
                if !device.host.isEmpty {
                    LabeledContent("Host", value: "\(device.host):\(device.port)")
                }
            }

            Section("Control") {
                Toggle("Encendido", isOn: Binding(get: { device.isOn }, set: { newValue in
                    manager.setPower(device, on: newValue)
                }))

                if device.type == .dimmer || device.type == .light || device.type == .rgbLight {
                    VStack(alignment: .leading) {
                        Text("Brillo: \(device.brightness)%")
                        Slider(value: Binding(get: { Double(device.brightness) }, set: { manager.setBrightness(device, value: Int($0)) }),
                               in: 0...100, step: 1)
                    }
                }

                if device.type == .rgbLight {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Color")
                        ColorPicker("Seleccionar color", selection: Binding(
                            get: { Color(red: device.colorRed, green: device.colorGreen, blue: device.colorBlue) },
                            set: { c in
                                let ui = UIColor(c)
                                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                                ui.getRed(&r, green: &g, blue: &b, alpha: &a)
                                manager.setColor(device, r: Double(r), g: Double(g), b: Double(b))
                            }), supportsOpacity: false)
                    }
                }

                if device.type == .thermostat {
                    Stepper("Temperatura: \(device.temperature, specifier: "%.1f")°C",
                            value: Binding(get: { device.temperature }, set: { manager.setTemperature(device, value: $0) }),
                            in: 5...35, step: 0.5)
                }

                if device.type == .curtain || device.type == .fan {
                    VStack(alignment: .leading) {
                        Text("Posición: \(device.position)%")
                        Slider(value: Binding(get: { Double(device.position) }, set: { manager.setPosition(device, value: Int($0)) }),
                               in: 0...100, step: 1)
                    }
                }

                if device.type == .lock {
                    Toggle("Bloqueado", isOn: Binding(get: { device.isLocked }, set: { manager.setLocked(device, locked: $0) }))
                }

                if device.type == .sensor {
                    LabeledContent("Lectura", value: String(format: "%.1f", device.temperature))
                }

                Button {
                    manager.resend(device)
                } label: {
                    Label("Reenviar estado al dispositivo", systemImage: "paperplane")
                }
            }

            Section("Editar") {
                TextField("Nombre", text: $device.name)
                Picker("Habitación", selection: $device.roomName) {
                    ForEach(manager.rooms, id: \.name) { r in
                        Text(r.name).tag(r.name)
                    }
                    Text("Sin habitación").tag("Sin habitación")
                }
                TextField("Notas", text: $device.notes, axis: .vertical)
            }

            Section {
                Button(role: .destructive) {
                    manager.deleteDevice(device)
                    dismiss()
                } label: {
                    Label("Eliminar dispositivo", systemImage: "trash")
                }
            }
        }
        .navigationTitle(device.name)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            // Guarda los cambios hechos en la sección "Editar".
            manager.updateDevice(device)
        }
    }
}