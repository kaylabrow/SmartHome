import SwiftUI
import SwiftData

struct HomeView: View {
    @StateObject private var manager = DeviceManager.shared
    @State private var showingAdd = false

    private var unassignedDevices: [Device] {
        manager.devices.filter { device in
            !manager.rooms.contains(where: { $0.name == device.roomName })
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        StatCard(title: "Dispositivos",
                                 value: "\(manager.devices.count)",
                                 icon: "lightbulb.fill",
                                 color: .yellow)
                        StatCard(title: "Encendidos",
                                 value: "\(manager.devices.filter { $0.isOn }.count)",
                                 icon: "power",
                                 color: .green)
                        StatCard(title: "Habitaciones",
                                 value: "\(manager.rooms.count)",
                                 icon: "house.fill",
                                 color: .blue)
                    }
                    .padding(.horizontal)

                    if let error = manager.lastError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal)
                    }

                    if !manager.scenes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Escenas rápidas")
                                .font(.headline)
                                .padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(manager.scenes) { scene in
                                        Button {
                                            manager.runScene(scene)
                                        } label: {
                                            VStack(spacing: 6) {
                                                Image(systemName: scene.icon)
                                                    .font(.title2)
                                                Text(scene.name)
                                                    .font(.caption)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 82, height: 82)
                                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    ForEach(manager.rooms) { room in
                        let devices = manager.devices(in: room.name)
                        if !devices.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(room.name)
                                    .font(.headline)
                                    .padding(.horizontal)
                                ForEach(devices) { device in
                                    DeviceRow(device: device)
                                        .padding(.horizontal)
                                }
                            }
                        }
                    }

                    if !unassignedDevices.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Sin habitación")
                                .font(.headline)
                                .padding(.horizontal)
                            ForEach(unassignedDevices) { device in
                                DeviceRow(device: device)
                                    .padding(.horizontal)
                            }
                        }
                    }

                    if manager.devices.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "lightbulb.slash")
                                .font(.system(size: 48))
                                .foregroundStyle(.secondary)
                            Text("Aún no tienes dispositivos")
                                .font(.headline)
                            Text("Escanea la red o agrega uno manualmente.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button {
                                manager.scanForDevices()
                            } label: {
                                if manager.isScanning {
                                    ProgressView()
                                } else {
                                    Label("Escanear red", systemImage: "antenna.radiowaves.left.and.right")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 40)
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Smart Home")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        manager.scanForDevices()
                    } label: {
                        if manager.isScanning {
                            ProgressView()
                        } else {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                        }
                    }
                    .disabled(manager.isScanning)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                AddDeviceView()
            }
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.title2.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct DeviceRow: View {
    let device: Device
    @StateObject private var manager = DeviceManager.shared
    @State private var showingDetail = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: device.type.icon)
                .font(.title2)
                .foregroundStyle(device.isOn ? device.type.color : .secondary)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.headline)
                Text(device.roomName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !device.isOnline {
                Image(systemName: "wifi.slash").foregroundStyle(.red).font(.caption)
            }
            Button {
                manager.setPower(device, on: !device.isOn)
            } label: {
                Image(systemName: "power")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(device.isOn ? Color.green : Color.secondary)
                    .frame(width: 44, height: 44)
                    .background(device.isOn ? Color.green.opacity(0.18) : Color.gray.opacity(0.12),
                                in: Circle())
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onEnded { value in
                        if value.translation.width > 30 {
                            manager.setPower(device, on: true)
                        } else if value.translation.width < -30 {
                            manager.setPower(device, on: false)
                        }
                    }
            )
            .accessibilityLabel(device.isOn ? "Apagar" : "Encender")
            .accessibilityAddTraits(.isButton)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .onTapGesture { showingDetail = true }
        .sheet(isPresented: $showingDetail) {
            NavigationStack {
                DeviceDetailView(device: device)
            }
        }
    }
}
