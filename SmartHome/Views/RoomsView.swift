import SwiftUI
import SwiftData

struct RoomsView: View {
    @StateObject private var manager = DeviceManager.shared
    @State private var showingAdd = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(manager.rooms) { room in
                    NavigationLink {
                        RoomDetailView(room: room)
                    } label: {
                        HStack {
                            Image(systemName: room.icon)
                                .foregroundStyle(Color(hex: room.colorHex))
                                .frame(width: 32)
                            VStack(alignment: .leading) {
                                Text(room.name).font(.headline)
                                Text("\(manager.devices(in: room.name).count) dispositivos")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            manager.deleteRoom(room)
                        } label: { Label("Eliminar", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle("Habitaciones")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) { AddRoomView() }
        }
    }
}

struct RoomDetailView: View {
    let room: Room
    @StateObject private var manager = DeviceManager.shared

    var body: some View {
        List {
            ForEach(manager.devices(in: room.name)) { device in
                NavigationLink {
                    DeviceDetailView(device: device)
                } label: {
                    HStack {
                        Image(systemName: device.type.icon).foregroundStyle(device.type.color)
                        Text(device.name)
                        Spacer()
                        if device.isOn { Image(systemName: "circle.fill").foregroundStyle(.green).font(.caption) }
                    }
                }
            }
        }
        .navigationTitle(room.name)
    }
}

struct AddRoomView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var manager = DeviceManager.shared
    @State private var name = ""
    @State private var icon = "house.fill"
    @State private var colorHex = "#007AFF"

    let icons = ["house.fill", "sofa.fill", "bed.double.fill", "fork.knife", "shower.fill", "tree.fill", "desktopcomputer", "car.fill", "figure.walk"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre", text: $name)
                Picker("Icono", selection: $icon) {
                    ForEach(icons, id: \.self) { i in
                        Image(systemName: i).tag(i)
                    }
                }
                .pickerStyle(.navigationLink)
            }
            .navigationTitle("Nueva habitación")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        manager.addRoom(Room(name: name, icon: icon, colorHex: colorHex, order: manager.rooms.count))
                        dismiss()
                    }
                    .disabled(name.isEmpty)
                }
            }
        }
    }
}