import AppKit
import GrabGistCore
import SwiftUI

/// The result window, opened on request (toast click, menu, ⌃⇧0).
@MainActor
final class ResultPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(model: AppModel) {
        if panel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 380),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.title = "GrabGist"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.backgroundColor = Theme.nsBackground
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.level = .floating
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.collectionBehavior.insert(.moveToActiveSpace)
            panel.minSize = NSSize(width: 440, height: 260)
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
        AppModel.shared.resultClosed()
    }
}

struct ResultView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.line).frame(height: 1)
            content
            Rectangle().fill(Theme.line).frame(height: 1)
            footer
        }
        .background(Theme.background)
        .ignoresSafeArea(edges: .top)
        .preferredColorScheme(.dark)
    }

    // MARK: Header: mode tabs and engine

    private var header: some View {
        HStack(spacing: 10) {
            ModeTabs(selected: model.lastMode, enabled: model.hasLastImage && !model.isWorking) { mode in
                model.rerun(mode: mode)
            }
            Spacer()
            Menu {
                ForEach(EngineID.allCases, id: \.self) { engine in
                    Button(engine.displayName + (engine.isLocal ? "" : " (cloud)")) { model.rerun(engine: engine) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("Re-run with").foregroundStyle(Theme.muted)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.faint)
                }
                .font(Theme.small)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(!model.hasLastImage || model.isWorking)
        }
        .padding(.leading, 78) // room for the window buttons
        .padding(.trailing, 12)
        .frame(height: 44)
    }

    // MARK: Body

    @ViewBuilder private var content: some View {
        if model.isWorking {
            if model.partialText.isEmpty {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.small).tint(Theme.text2)
                    Text("Reading with \(model.workingEngine?.displayName ?? "…")")
                        .font(Theme.small).foregroundStyle(Theme.muted)
                    Button("Cancel") { model.cancel() }.buttonStyle(.themed)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(model.partialText + " ▍")
                        .font(Theme.body)
                        .foregroundStyle(Theme.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
        } else if let error = model.lastError {
            VStack(alignment: .leading, spacing: 8) {
                Label("Couldn't read it", systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.danger)
                Text(error).font(Theme.small).foregroundStyle(Theme.text2).textSelection(.enabled)
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        } else if let result = model.lastResult {
            VStack(alignment: .leading, spacing: 0) {
                ResultTextView(text: $model.resultText, monospaced: result.mode == .raw || result.mode == .markdown)
                if !result.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(result.notes, id: \.self) { note in
                            Text(note).font(Theme.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }
            }
        } else {
            Text("Press \(model.shortcut(for: .raw)) to grab text.")
                .font(Theme.small).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if let result = model.lastResult, !model.isWorking {
                EngineTag(engine: result.engine)
                Text(AppModel.format(result.duration))
                    .font(Theme.caption).foregroundStyle(Theme.muted)
                    .help(result.timings.map { "\($0.step): \(AppModel.format($0.duration))" }.joined(separator: "\n"))
                Text("·").foregroundStyle(Theme.faint)
                Text(AppModel.wordCount(model.resultText)).font(Theme.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            if model.lastResult != nil, !model.isWorking {
                Text("Copied to clipboard").font(Theme.caption).foregroundStyle(Theme.faint)
                Button {
                    model.copyResult()
                } label: {
                    HStack(spacing: 6) {
                        Text("Copy")
                        Text("⌘↩").foregroundStyle(Color.black.opacity(0.55))
                    }
                }
                .buttonStyle(.themedProminent)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Theme.raised)
    }
}

/// Raw · Markdown · Gist · Translate. Picking one re-runs the same screenshot.
struct ModeTabs: View {
    let selected: ExtractionMode
    let enabled: Bool
    let onSelect: (ExtractionMode) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ExtractionMode.allCases, id: \.self) { mode in
                Button { onSelect(mode) } label: {
                    Text(mode.displayName)
                        .font(.system(size: 12, weight: mode == selected ? .semibold : .regular))
                        .foregroundStyle(mode == selected ? Theme.text : Theme.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(mode == selected ? Theme.surface2 : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(mode == selected ? Theme.lineStrong : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled && mode != selected)
            }
        }
        .padding(2)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
        .opacity(enabled ? 1 : 0.7)
    }
}

struct EngineTag: View {
    let engine: EngineID

    var body: some View {
        Tag(
            text: engine.displayName,
            systemImage: engine.isLocal ? "lock.fill" : "cloud.fill",
            color: engine.isLocal ? Theme.accent : Theme.cloud
        )
        .help(engine.isLocal ? "Ran on this Mac." : "The screenshot was sent to the cloud.")
    }
}

/// Editable result text. An NSTextView rather than TextEditor, for wide tab stops so
/// columns read as columns, and themed colors.
struct ResultTextView: NSViewRepresentable {
    @Binding var text: String
    var monospaced: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.textContainerInset = NSSize(width: 14, height: 12)
        view.insertionPointColor = NSColor(Theme.accent)
        view.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accent).withAlphaComponent(0.25)]
        apply(to: view)
        view.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let view = scroll.documentView as! NSTextView
        apply(to: view)
        if view.string != text { view.string = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    private func apply(to view: NSTextView) {
        let font = monospaced
            ? NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
            : NSFont.systemFont(ofSize: 13)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.tabStops = []
        // Twelve characters per column: enough for most cells to line up.
        paragraph.defaultTabInterval = ("M" as NSString).size(withAttributes: [.font: font]).width * 12
        view.font = font
        view.textColor = NSColor(Theme.text)
        view.defaultParagraphStyle = paragraph
        view.typingAttributes = [.font: font, .foregroundColor: NSColor(Theme.text), .paragraphStyle: paragraph]
        if let storage = view.textStorage, storage.length > 0 {
            storage.addAttributes([.font: font, .foregroundColor: NSColor(Theme.text), .paragraphStyle: paragraph],
                                  range: NSRange(location: 0, length: storage.length))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}
