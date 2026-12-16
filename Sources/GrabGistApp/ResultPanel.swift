import AppKit
import GrabGistCore
import SwiftUI

/// A floating window with the extracted text.
@MainActor
final class ResultPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var model: AppModel?

    func show(model: AppModel) {
        self.model = model
        if panel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 340),
                styleMask: [.titled, .closable, .resizable, .utilityWindow],
                backing: .buffered,
                defer: false
            )
            panel.title = "GrabGist"
            panel.level = .floating
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.collectionBehavior.insert(.moveToActiveSpace)
            panel.delegate = self
            panel.contentView = NSHostingView(rootView: ResultView(model: model))
            panel.center()
            self.panel = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        panel?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        model?.closeResult()
    }
}

struct ResultView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isWorking {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Reading with \(model.workingEngine?.displayName ?? "…")")
                    Spacer()
                    Button("Cancel") { model.cancel() }
                }
                Spacer()
            } else if let error = model.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Spacer()
            } else if let result = model.lastResult {
                TextEditor(text: $model.resultText)
                    .font(.system(.body, design: result.mode == .raw ? .monospaced : .default))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                ForEach(result.notes, id: \.self) { note in
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    EngineBadge(engine: result.engine)
                    Text("\(result.mode.displayName) · \(result.duration.formatted(.units(allowed: [.seconds, .milliseconds], width: .abbreviated)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu("Re-run with") {
                        ForEach(EngineID.allCases, id: \.self) { engine in
                            Button(engine.displayName + (engine.isLocal ? "" : " (cloud)")) { model.rerun(with: engine) }
                        }
                    }
                    .fixedSize()
                    Button("Copy") { model.copyResult() }
                        .keyboardShortcut(.defaultAction)
                }
                Text("Copied to the clipboard.").font(.caption2).foregroundStyle(.tertiary)
            } else {
                Text("Press ⌃⇧1 to grab text.").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(14)
        .frame(minWidth: 420, minHeight: 240)
    }
}

struct EngineBadge: View {
    let engine: EngineID

    var body: some View {
        Label(engine.displayName, systemImage: engine.isLocal ? "lock.laptopcomputer" : "cloud")
            .font(.caption)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(engine.isLocal ? Color.green.opacity(0.15) : Color.orange.opacity(0.15), in: Capsule())
            .help(engine.isLocal ? "Ran on this Mac." : "The screenshot was sent to the cloud.")
    }
}
