import AppKit
import SwiftUI

@main
@MainActor
struct CodeIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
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

        #if DEBUG
        Divider()

        Menu {
            Button("Déclencher un faux code Gmail") {
                model.triggerDebugGmailCode()
            }
            Button("Fermer l’îlot") {
                model.islandController.clear()
            }
        } label: {
            Label("Debug", systemImage: "ladybug")
        }
        #endif

        Divider()

        Button("Quitter Code Island") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
