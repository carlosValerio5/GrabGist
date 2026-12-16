import AppKit
import GrabGistCore
import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case general, engines, shortcuts, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .engines: "Engines"
        case .shortcuts: "Shortcuts"
        case .about: "About"
        }
    }

    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .engines: "cpu"
        case .shortcuts: "command"
        case .about: "info.circle"
        }
    }
}

/// The main window: settings and status, Cursor-style. It opens on first launch, when
/// the app is opened again from Finder or Spotlight, and from the menu bar, never per grab.
@MainActor
@Observable
final class AppWindows {
    static let shared = AppWindows()

    var pane: Pane = .general
    @ObservationIgnored private var main: NSWindow?

    func showMain(_ pane: Pane? = nil) {
        if let pane { self.pane = pane }
        let window = main ?? makeWindow()
        main = window
        if !window.isVisible {
            center(window, onScreenWith: NSEvent.mouseLocation)
        }
        // A menu bar app is never the active app when opened; force the window in front.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "GrabGist"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = Theme.nsBackground
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        let host = NSHostingView(rootView: MainView(model: AppModel.shared, windows: self))
        host.sizingOptions = []
        window.contentView = host
        return window
    }

    private func center(_ window: NSWindow, onScreenWith point: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            window.center()
            return
        }
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + visible.height / 10))
    }
}

struct MainView: View {
    @Bindable var model: AppModel
    @Bindable var windows: AppWindows

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.line).frame(width: 1)
            ScrollView {
                pane
                    .padding(.horizontal, 32)
                    .padding(.top, 44)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 600, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .background(Theme.background)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .top)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("GrabGist").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)

            ForEach(Pane.allCases) { pane in
                SidebarItem(pane: pane, selected: windows.pane == pane) { windows.pane = pane }
            }
            Spacer()
            VisionStatusLine(state: model.visionState)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
        }
        .padding(.horizontal, 10)
        .padding(.top, 46)
        .padding(.bottom, 14)
        .frame(width: 190)
        .frame(maxHeight: .infinity)
        .background(Theme.raised)
    }

    @ViewBuilder private var pane: some View {
        switch windows.pane {
        case .general: GeneralPane(model: model)
        case .engines: EnginesPane(model: model)
        case .shortcuts: ShortcutsPane(model: model)
        case .about: AboutPane(model: model)
        }
    }
}

struct SidebarItem: View {
    let pane: Pane
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: pane.icon)
                    .font(.system(size: 12))
                    .frame(width: 16)
                    .foregroundStyle(selected ? Theme.text : Theme.muted)
                Text(pane.title)
                    .font(.system(size: 13, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.text2)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? Theme.surface2 : (hovering ? Theme.hover.opacity(0.6) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// "Text recognition ready" / "Loading…" with a colored dot.
struct VisionStatusLine: View {
    let state: VisionWarmup.State

    var body: some View {
        HStack(spacing: 7) {
            StatusDot(color: state == .ready ? Theme.accent : Theme.cloud)
            Text(state == .ready ? "Recognition ready" : "Loading recognition…")
                .font(Theme.caption)
                .foregroundStyle(Theme.muted)
        }
        .help(state == .ready
            ? "Apple Vision's accurate model is loaded."
            : "Loading Apple Vision's accurate model. This happens once per install and takes about 25 seconds; grabs use the quick model meanwhile.")
    }
}
