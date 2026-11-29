import SwiftUI
import SwiftData

struct DevicesView: View {
    @StateObject private var manager = DeviceManager.shared
    @State private var filter: DeviceType? = nil
    @State private var searchText = ""
    @State private var showingAdd = false

    var filtered: [Device] {
        manager.devices.filter { d in
            (filter == nil || d.type == filter) &&
            (searchText.isEmpty || d.name.localizedCaseInsensitiveContains(searchText))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            FilterChip(title: "Todos", selected: filter == nil) { filter = nil }
                            ForEach(DeviceType.allCases) { t in
                                FilterChip(title: t.rawValue, selected: filter == t) { filter = t }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .padding(.vertical, 4)
                }

                ForEach(filtered) { device in
                    NavigationLink {
                        DeviceDetailView(device: device)
                    } label: {
                        HStack {
                            Image(systemName: device.type.icon).foregroundStyle(device.type.color)
                            VStack(alignment: .leading) {
                                Text(device.name)
                                Text("\(device.protocolType.rawValue) · \(device.roomName)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if device.isOn { Image(systemName: "circle.fill").foregroundStyle(.green).font(.caption) }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            manager.deleteDevice(device)
                        } label: { Label("Eliminar", systemImage: "trash") }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Buscar dispositivos")
            .navigationTitle("Dispositivos")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) { AddDeviceView() }
        }
    }
}

struct FilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(selected ? Color.accentColor : Color.gray.opacity(0.2), in: Capsule())
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}