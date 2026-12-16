import AppKit
import SwiftUI

enum ToastContent: Equatable {
    case working(title: String, detail: String)
    case done(title: String, detail: String, warning: String? = nil)
    case info(String)
    case error(String)

    /// How long it stays up; nil while work is in progress.
    var lifetime: Duration? {
        switch self {
        case .working: nil
        case .done(_, _, let warning): warning == nil ? .seconds(1.8) : .seconds(3)
        case .info: .seconds(2.5)
        case .error: .seconds(6)
        }
    }
}

/// A small dark capsule near the bottom of the screen. It never takes focus from the app
/// you're in; clicking it opens the result window.
@MainActor
final class ToastController {
    private var panel: NSPanel?
    private let state = ToastState()
    private var hideTask: Task<Void, Never>?

    /// - Parameter sticky: stay up until replaced (used for README screenshots).
    func show(_ content: ToastContent, sticky: Bool = false) {
        state.content = content
        let panel = panel ?? makePanel()
        self.panel = panel
        position(panel)
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        hideTask?.cancel()
        if !sticky, let lifetime = content.lifetime {
            hideTask = Task {
                try? await Task.sleep(for: lifetime)
                guard !Task.isCancelled else { return }
                hide()
            }
        }
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                if panel.alphaValue == 0 { panel.orderOut(nil) }
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 52),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)
        let view = NSHostingView(rootView: ToastView(state: state) { [weak self] in
            self?.hide()
            AppModel.shared.showResult()
        })
        view.sizingOptions = []
        panel.contentView = view
        return panel
    }

    /// Bottom-center of the screen the mouse is on.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.minY + 72))
    }
}

@MainActor
@Observable
final class ToastState {
    var content: ToastContent = .info("")
}

struct ToastView: View {
    let state: ToastState
    let onClick: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            capsule
            Spacer(minLength: 0)
        }
        .frame(width: 420, height: 52)
    }

    private var capsule: some View {
        HStack(spacing: 9) {
            icon
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            if let detail {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let warning {
                Tag(text: warning, color: Theme.cloud)
            }
            if case .working = state.content {
                Button { AppModel.shared.cancel() } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                .help("Cancel")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(hovering ? Theme.surface2 : Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.lineStrong))
        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onClick)
        .help("Open the result")
        .animation(.easeOut(duration: 0.15), value: state.content)
    }

    @ViewBuilder private var icon: some View {
        switch state.content {
        case .working:
            ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 14, height: 14).tint(Theme.text2)
        case .done(_, _, let warning):
            Image(systemName: "checkmark.circle.fill").foregroundStyle(warning == nil ? Theme.accent : Theme.cloud)
        case .info:
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.muted)
        case .error:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.danger)
        }
    }

    private var title: String {
        switch state.content {
        case .working(let title, _), .done(let title, _, _): title
        case .info(let message): message
        case .error: "Couldn't read it"
        }
    }

    private var detail: String? {
        switch state.content {
        case .working(_, let detail), .done(_, let detail, _): detail
        case .info: nil
        case .error(let message): message
        }
    }

    private var warning: String? {
        if case .done(_, _, let warning) = state.content { return warning }
        return nil
    }
}
