import AppKit
import GrabGistCore
import SwiftUI

/// The app's ordinary windows: Home (shown whenever the app is opened) and Settings.
/// GrabGist has no Dock icon, and macOS can hide its menu bar icon behind the notch or
/// when the menu bar is full, so opening the app must always show something.
@MainActor
final class AppWindows {
    static let shared = AppWindows()

    private var home: NSWindow?
    private var settings: NSWindow?

    func showHome() {
        if home == nil {
            home = makeWindow(title: "GrabGist", content: HomeView(model: AppModel.shared))
        }
        present(home)
    }

    func hideHome() {
        home?.orderOut(nil)
    }

    func showSettings() {
        if settings == nil {
            settings = makeWindow(title: "GrabGist Settings", content: SettingsView(model: AppModel.shared))
        }
        present(settings)
    }

    private func makeWindow(title: String, content: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        // Follow the user to their current Space instead of switching back to an old one.
        window.collectionBehavior.insert(.moveToActiveSpace)
        return window
    }

    private func present(_ window: NSWindow?) {
        guard let window else { return }
        if !window.isVisible {
            center(window, onScreenWith: NSEvent.mouseLocation)
        }
        // A menu bar app opened from Finder or a terminal is not the active app, and
        // macOS treats a plain `activate()` as a polite request it may refuse, which left
        // the window behind the frontmost app. Force it in front.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func center(_ window: NSWindow, onScreenWith point: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            window.center()
            return
        }
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2 + visible.height / 6
        ))
    }
}

struct HomeView: View {
    @Bindable var model: AppModel
    @State private var hasPermission = ScreenCapture.hasPermission()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("GrabGist is running", systemImage: "text.viewfinder")
                    .font(.title2.bold())
                Text("Press a shortcut anywhere, drag over some text, and the result is copied to your clipboard. GrabGist also has a menu bar icon; if you can't see it, the menu bar may be full or hiding it behind the camera notch.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !hasPermission {
                GroupBox {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Screen Recording permission is needed before you can grab text.")
                            Text("Allow it, then quit and reopen GrabGist.")
                                .foregroundStyle(.secondary)
                            Button("Allow Screen Recording…") {
                                if !ScreenCapture.requestPermission() {
                                    ScreenCapture.explainPermission()
                                }
                                hasPermission = ScreenCapture.hasPermission()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                ForEach(Array(ExtractionMode.allCases.enumerated()), id: \.element) { index, mode in
                    GridRow {
                        Text("⌃⇧\(index + 1)").font(.body.monospaced())
                        Text(mode.displayName)
                        Text(model.settings.engine(for: mode).displayName).foregroundStyle(.secondary)
                        Button("Grab") {
                            AppWindows.shared.hideHome()
                            model.grab(mode)
                        }
                    }
                }
            }

            HStack {
                Button("Settings…") { AppWindows.shared.showSettings() }
                Spacer()
                Button("Quit GrabGist") { NSApp.terminate(nil) }
            }
        }
        .padding(20)
        .frame(width: 460)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasPermission = ScreenCapture.hasPermission()
        }
    }
}
