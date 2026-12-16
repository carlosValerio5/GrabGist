import AppKit
import GrabGistCore
import SwiftUI

@main
struct GrabGistApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuPopover(model: model)
        } label: {
            if model.isWorking {
                Image(systemName: "hourglass")
            } else {
                Image(nsImage: MenuBarGlyph.image)
            }
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only, also when run unbundled with `swift run`.
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        MainActor.assumeIsolated {
            let showMain = AppModel.shared.start()
            #if DEBUG
            if let preview = UserDefaults.standard.string(forKey: "GrabGistPreview") {
                AppModel.shared.showPreview(preview)
                return
            }
            #endif
            if showMain { AppWindows.shared.showMain() }
        }
    }

    /// Opening the app again (Finder, Spotlight, `open`) shows the main window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { AppWindows.shared.showMain() }
        return false
    }
}

extension AppWindows {
    /// Gets GrabGist's own windows out of the way before the user selects a region.
    func hideForCapture() {
        for window in NSApp.windows where window.isVisible && !(window is NSPanel && window.level == .statusBar) {
            if window.className.contains("MenuBarExtra") || window.title == "GrabGist" {
                window.orderOut(nil)
            }
        }
    }
}

/// The menu bar pop-over: four grab rows, the last result, and the way into the app.
struct MenuPopover: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            divider
            VStack(spacing: 1) {
                ForEach(ExtractionMode.allCases, id: \.self) { mode in
                    HoverRow {
                        run { model.grab(mode) }
                    } content: {
                        HStack(spacing: 10) {
                            Image(systemName: icon(for: mode))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.muted)
                                .frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(mode.displayName).font(Theme.body).foregroundStyle(Theme.text)
                                Text(model.settings.engine(for: mode).displayName)
                                    .font(Theme.caption).foregroundStyle(Theme.faint)
                            }
                            Spacer()
                            KeyCap(text: model.shortcut(for: mode))
                        }
                    }
                }
            }
            .padding(6)

            if let result = model.lastResult, !model.isWorking {
                divider
                HoverRow {
                    close()
                    model.showResult()
                } content: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Last result").font(Theme.caption).foregroundStyle(Theme.faint)
                            Spacer()
                            KeyCap(text: "\(model.hotKeyModifiers.symbols)0")
                        }
                        Text(result.text)
                            .font(Theme.small)
                            .foregroundStyle(Theme.text2)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(6)
            }

            divider
            HStack(spacing: 4) {
                footerButton("From clipboard", icon: "doc.on.clipboard") { run { model.extractFromClipboard(.raw) } }
                footerButton("From file…", icon: "photo") { close(); model.openImage(.raw) }
                Spacer()
                footerButton(nil, icon: "gearshape") { close(); AppWindows.shared.showMain() }
                    .help("Open GrabGist")
                footerButton(nil, icon: "power") { NSApp.terminate(nil) }
                    .help("Quit GrabGist")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .frame(width: 300)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 8) {
            BrandMark(size: 16)
            Text("GrabGist").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer()
            if !model.hasScreenPermission {
                Button { close(); AppWindows.shared.showMain(.general) } label: {
                    Tag(text: "Needs permission", systemImage: "exclamationmark.triangle.fill", color: Theme.cloud)
                }
                .buttonStyle(.plain)
            } else if model.isWorking {
                ProgressView().controlSize(.mini).tint(Theme.muted)
            } else {
                VisionStatusLine(state: model.visionState)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }

    private func footerButton(_ title: String?, icon: String, action: @escaping () -> Void) -> some View {
        HoverRow(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11))
                if let title { Text(title).font(Theme.caption) }
            }
            .foregroundStyle(Theme.muted)
        }
        .fixedSize()
    }

    private func icon(for mode: ExtractionMode) -> String {
        switch mode {
        case .raw: "text.alignleft"
        case .markdown: "number"
        case .gist: "sparkles"
        case .translate: "globe"
        }
    }

    private func close() {
        NSApp.keyWindow?.orderOut(nil)
    }

    /// Closes the pop-over first so it isn't in the way of the selection.
    private func run(_ action: @escaping @MainActor () -> Void) {
        close()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            action()
        }
    }
}
