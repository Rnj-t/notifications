import AppKit
import SwiftUI

@main
@MainActor
struct CodeIslandApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Code Island", id: "main") {
            ContentView()
                .environmentObject(model)
        }
        .defaultSize(width: 780, height: 760)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(model)
        } label: {
            Label("Code Island", systemImage: "rectangle.inset.top.and.bottom")
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
struct MenuBarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("Code Island · \(model.statusTitle)")

        if let email = model.accountEmail {
            Text(email)
        }

        Divider()

        Button("Ouvrir Code Island") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }

        Button("Vérifier maintenant") {
            Task { await model.pollNow() }
        }
        .disabled(model.connectionState != .connected || model.isBusy)

        Divider()

        Button("Quitter Code Island") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
