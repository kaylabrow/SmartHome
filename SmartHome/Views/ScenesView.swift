import SwiftUI
import SwiftData

struct ScenesView: View {
    @StateObject private var manager = DeviceManager.shared
    @State private var showingAdd = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(manager.scenes) { scene in
                    HStack {
                        Image(systemName: scene.icon).font(.title2).foregroundStyle(.purple)
                        VStack(alignment: .leading) {
                            Text(scene.name).font(.headline)
                            Text("\(scene.actions.count) acciones").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            manager.runScene(scene)
                        } label: {
                            Image(systemName: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            manager.deleteScene(scene)
                        } label: { Label("Eliminar", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle("Escenas")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) { AddSceneView() }
        }
    }
}

struct AddSceneView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var manager = DeviceManager.shared
    @State private var name = ""
    @State private var selected: Set<UUID> = []
    @State private var onStates: [UUID: Bool] = [:]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre de la escena", text: $name)
                Section("Dispositivos") {
                    ForEach(manager.devices) { device in
                        Toggle(isOn: Binding(
                            get: { selected.contains(device.id) },
                            set: { v in
                                if v { selected.insert(device.id); onStates[device.id] = true }
                                else { selected.remove(device.id) }
                            })) {
                            HStack {
                                Image(systemName: device.type.icon)
                                Text(device.name)
                            }
                        }
                        if selected.contains(device.id) {
                            Toggle("Encender", isOn: Binding(
                                get: { onStates[device.id] ?? true },
                                set: { onStates[device.id] = $0 }))
                                .padding(.leading, 28)
                        }
                    }
                }
            }
            .navigationTitle("Nueva escena")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let actions = selected.compactMap { id -> SceneAction? in
                            guard let d = manager.devices.first(where: { $0.id == id }) else { return nil }
                            return SceneAction(deviceID: d.id, deviceName: d.name, isOn: onStates[id] ?? true,
                                             brightness: d.brightness)
                        }
                        manager.addScene(HomeScene(name: name, icon: "sparkles", actions: actions))
                        dismiss()
                    }
                    .disabled(name.isEmpty || selected.isEmpty)
                }
            }
        }
    }
}