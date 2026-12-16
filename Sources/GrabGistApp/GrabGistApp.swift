import AppKit
import GrabGistCore
import SwiftUI

@main
struct GrabGistApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra("GrabGist", systemImage: model.isWorking ? "hourglass" : "text.viewfinder") {
            MenuContent(model: model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only, also when run unbundled with `swift run`.
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated {
            for (index, mode) in ExtractionMode.allCases.enumerated() {
                HotKeyCenter.shared.register(digit: index + 1) {
                    AppModel.shared.grab(mode)
                }
            }
            AppWindows.shared.showHome()
        }
    }

    /// Opening the app again (Finder, Spotlight, `open`) shows the Home window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { AppWindows.shared.showHome() }
        return false
    }
}

struct MenuContent: View {
    @Bindable var model: AppModel

    var body: some View {
        ForEach(Array(ExtractionMode.allCases.enumerated()), id: \.element) { index, mode in
            Button("Grab \(mode.displayName) — \(model.settings.engine(for: mode).displayName)") {
                model.grab(mode)
            }
            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.control, .shift])
        }
        Divider()
        Menu("From Clipboard Image") {
            ForEach(ExtractionMode.allCases, id: \.self) { mode in
                Button(mode.displayName) { model.extractFromClipboard(mode) }
            }
        }
        Menu("From Image File…") {
            ForEach(ExtractionMode.allCases, id: \.self) { mode in
                Button(mode.displayName) { model.openImage(mode) }
            }
        }
        if model.lastResult != nil || model.lastError != nil {
            Button("Show Last Result") { model.showResult() }
        }
        if model.isWorking {
            Button("Cancel") { model.cancel() }
        }
        Divider()
        Button("Show GrabGist Window") { AppWindows.shared.showHome() }
        Button("Settings…") { AppWindows.shared.showSettings() }
        .keyboardShortcut(",")
        Button("Quit GrabGist") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
