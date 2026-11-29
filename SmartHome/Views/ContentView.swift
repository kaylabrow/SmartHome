import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var manager = DeviceManager.shared
    @State private var selectedTab: Tab = .home

    enum Tab: String, CaseIterable {
        case home = "Inicio"
        case devices = "Dispositivos"
        case rooms = "Habitaciones"
        case scenes = "Escenas"
        case settings = "Ajustes"

        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .devices: return "lightbulb.fill"
            case .rooms: return "square.grid.2x2.fill"
            case .scenes: return "sparkles"
            case .settings: return "gearshape.fill"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem { Label(Tab.home.rawValue, systemImage: Tab.home.icon) }
                .tag(Tab.home)
            DevicesView()
                .tabItem { Label(Tab.devices.rawValue, systemImage: Tab.devices.icon) }
                .tag(Tab.devices)
            RoomsView()
                .tabItem { Label(Tab.rooms.rawValue, systemImage: Tab.rooms.icon) }
                .tag(Tab.rooms)
            ScenesView()
                .tabItem { Label(Tab.scenes.rawValue, systemImage: Tab.scenes.icon) }
                .tag(Tab.scenes)
            SettingsView()
                .tabItem { Label(Tab.settings.rawValue, systemImage: Tab.settings.icon) }
                .tag(Tab.settings)
        }
        .onAppear {
            manager.configure(context: modelContext)
        }
    }
}