import SwiftUI
import SwiftData

@main
struct SmartHomeApp: App {
    let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: Device.self, Room.self, HomeScene.self, Automation.self)
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .modelContainer(container)
        }
    }
}