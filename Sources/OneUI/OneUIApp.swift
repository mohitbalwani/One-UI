import SwiftUI

struct OneUIApp: App {
    @StateObject private var store = SessionStore()

    var body: some Scene {
        Window("One UI", id: "main") {
            ContentView()
                .environmentObject(store)
        }
        .defaultSize(width: 880, height: 600)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Refresh") { store.refresh() }
                    .keyboardShortcut("r")
            }
        }

        MenuBarExtra {
            MenuBarContent()
                .environmentObject(store)
        } label: {
            let waiting = store.active.filter { $0.status == .waiting }.count
            Image(systemName: waiting > 0 ? "square.stack.3d.up.fill" : "square.stack.3d.up")
        }
    }
}
