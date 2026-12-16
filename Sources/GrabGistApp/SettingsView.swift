import GrabGistCore
import SwiftUI

/// Title and subtitle at the top of a pane.
struct PaneHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
            Text(subtitle).font(Theme.small).foregroundStyle(Theme.muted)
        }
        .padding(.bottom, 18)
    }
}

/// A small switch in the accent color.
struct ThemedToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle("", isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Theme.accent)
    }
}

// MARK: - General

struct GeneralPane: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "General", subtitle: "Grab text anywhere with a shortcut. It's copied right away.")

            if !model.hasScreenPermission || model.permissionRequested {
                permission
            }

            VStack(spacing: 8) {
                SectionLabel("Grab")
                Card {
                    ForEach(ExtractionMode.allCases, id: \.self) { mode in
                        GrabRow(model: model, mode: mode)
                    }
                }
            }

            VStack(spacing: 8) {
                SectionLabel("After a grab")
                Card {
                    SettingRow(title: "Open the result window",
                               detail: "Off: a small toast confirms the copy. Click it to see the text.") {
                        ThemedToggle(isOn: $model.openResultAfterGrab)
                    }
                    SettingRow(title: "Translate into", detail: "Language for the Translate mode.") {
                        ThemedTextField(placeholder: "English", text: $model.settings.targetLanguage, width: 160)
                    }
                }
            }

            VStack(spacing: 8) {
                SectionLabel("Text recognition")
                Card {
                    SettingRow(title: "Languages", detail: languagesDetail) {
                        VisionStatusLine(state: model.visionState)
                    }
                    SettingRow(title: "Detect the language automatically",
                               detail: "For text outside your Mac's languages. Makes the first load twice as long.") {
                        ThemedToggle(isOn: $model.settings.visionDetectLanguage)
                    }
                    SettingRow(title: "Correct spelling", detail: "Fixes misreadings with a dictionary. Turn off for code.") {
                        ThemedToggle(isOn: $model.settings.visionLanguageCorrection)
                    }
                }
            }
        }
    }

    private var languagesDetail: String {
        if model.settings.visionDetectLanguage { return "Detected automatically." }
        let codes = model.settings.visionLanguages.isEmpty ? VisionLanguages.forCurrentUser : model.settings.visionLanguages
        let names = codes.map { Locale.current.localizedString(forIdentifier: $0) ?? $0 }
        return names.joined(separator: ", ") + " — from System Settings → Language & Region."
    }

    @ViewBuilder private var permission: some View {
        let allowed = model.hasScreenPermission
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: allowed ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 18))
                .foregroundStyle(allowed ? Theme.accent : Theme.cloud)
            VStack(alignment: .leading, spacing: 2) {
                Text(allowed ? "Screen Recording is allowed" : "Allow Screen Recording to start")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                Text(allowed
                    ? "If grabs still fail, restart GrabGist so macOS applies it."
                    : "GrabGist only sees the area you select. Turn it on in System Settings, then restart GrabGist.")
                    .font(Theme.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !allowed {
                Button("Allow…") { model.requestScreenPermission() }.buttonStyle(.themedProminent)
            }
            if model.permissionRequested {
                Button("Restart GrabGist") { model.restart() }.buttonStyle(.themed)
            }
        }
        .padding(14)
        .background((allowed ? Theme.accent : Theme.cloud).opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder((allowed ? Theme.accent : Theme.cloud).opacity(0.3)))
    }
}

struct GrabRow: View {
    @Bindable var model: AppModel
    let mode: ExtractionMode
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            KeyCap(text: model.shortcut(for: mode)).frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(mode.displayName).font(Theme.body).foregroundStyle(Theme.text)
                Text(summary).font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer()
            Text(model.settings.engine(for: mode).displayName).font(Theme.small).foregroundStyle(Theme.faint)
            Button("Grab") {
                AppWindows.shared.hideForCapture()
                model.grab(mode)
            }
            .buttonStyle(.themed)
            .opacity(hovering ? 1 : 0.75)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .onHover { hovering = $0 }
    }

    private var summary: String {
        switch mode {
        case .raw: "The exact text, columns kept"
        case .markdown: "Headings, lists and tables"
        case .gist: "A short summary"
        case .translate: "In \(model.settings.targetLanguage)"
        }
    }
}

// MARK: - Engines

struct EnginesPane: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "Engines", subtitle: "Apple Vision runs on this Mac and is the default. AI engines are opt-in.")

            VStack(spacing: 8) {
                SectionLabel("Engine for each mode")
                Card {
                    ForEach(ExtractionMode.allCases, id: \.self) { mode in
                        SettingRow(title: mode.displayName) {
                            ThemedMenu(title: label(for: model.settings.engine(for: mode))) {
                                ForEach(EngineID.allCases, id: \.self) { engine in
                                    Button(label(for: engine)) { model.settings.setEngine(engine, for: mode) }
                                }
                            }
                        }
                    }
                    SettingRow(title: "Fall back to Apple Vision", detail: "If an AI engine fails, read the text locally instead of showing an error.") {
                        ThemedToggle(isOn: $model.settings.fallbackToVision)
                    }
                }
            }

            VStack(spacing: 8) {
                HStack {
                    SectionLabel("Status")
                    Button("Check again") { Task { await model.refreshAvailability() } }
                        .buttonStyle(.plain)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.muted)
                }
                Card {
                    ForEach(EngineID.allCases, id: \.self) { engine in
                        EngineStatusRow(engine: engine, availability: model.availability[engine])
                    }
                }
            }

            VStack(spacing: 8) {
                SectionLabel("Ollama · on this Mac")
                Card {
                    SettingRow(title: "Server") { ThemedTextField(placeholder: "http://127.0.0.1:11434", text: urlBinding) }
                    SettingRow(title: "Vision model", detail: "Reads screenshots directly.") {
                        ThemedTextField(placeholder: "gemma3:4b", text: $model.settings.ollama.visionModel)
                    }
                    SettingRow(title: "Text model", detail: "Writes Gist and Translate after Apple Vision.") {
                        ThemedTextField(placeholder: "llama3.2:3b", text: $model.settings.ollama.textModel)
                    }
                }
            }

            VStack(spacing: 8) {
                SectionLabel("Claude Code · cloud, uses your subscription")
                Card {
                    SettingRow(title: "claude path") {
                        ThemedTextField(placeholder: "Find automatically", text: claudePathBinding)
                    }
                    SettingRow(title: "Model") {
                        ThemedTextField(placeholder: "sonnet", text: $model.settings.claude.model)
                    }
                    SettingRow(title: "Load my Claude Code settings", detail: "Hooks and plugins. Slower; off keeps it around 3 s.") {
                        ThemedToggle(isOn: $model.settings.claude.loadUserSettings)
                    }
                }
                Text("Screenshots sent to Claude Code leave this Mac.")
                    .font(Theme.caption).foregroundStyle(Theme.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func label(for engine: EngineID) -> String {
        switch engine {
        case .appleVision: "Apple Vision"
        case .ollama: "Ollama · \(model.settings.ollama.visionModel)"
        case .claudeCode: "Claude Code (cloud)"
        }
    }

    private var urlBinding: Binding<String> {
        Binding(
            get: { model.settings.ollama.baseURL.absoluteString },
            set: { if let url = URL(string: $0), url.scheme != nil { model.settings.ollama.baseURL = url } }
        )
    }

    private var claudePathBinding: Binding<String> {
        Binding(
            get: { model.settings.claude.executablePath ?? "" },
            set: { model.settings.claude.executablePath = $0.isEmpty ? nil : $0 }
        )
    }
}

struct EngineStatusRow: View {
    let engine: EngineID
    let availability: EngineAvailability?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Group {
                switch availability {
                case .available: StatusDot(color: Theme.accent)
                case .unavailable: StatusDot(color: Theme.faint)
                case nil: ProgressView().controlSize(.mini).tint(Theme.muted)
                }
            }
            .frame(width: 12)
            Text(engine.displayName).font(Theme.body).foregroundStyle(Theme.text)
            Tag(text: engine.isLocal ? "Local" : "Cloud",
                systemImage: engine.isLocal ? "lock.fill" : "cloud.fill",
                color: engine.isLocal ? Theme.accent : Theme.cloud)
            Spacer()
            switch availability {
            case .available: Text("Ready").font(Theme.small).foregroundStyle(Theme.accent)
            case .unavailable(let reason):
                Text(reason).font(Theme.small).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 300, alignment: .trailing)
                    .textSelection(.enabled)
            case nil: Text("Checking…").font(Theme.small).foregroundStyle(Theme.faint)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Shortcuts

struct ShortcutsPane: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "Shortcuts", subtitle: "Work in every app. No Accessibility permission needed.")

            VStack(spacing: 8) {
                SectionLabel("Modifier keys")
                Card {
                    SettingRow(title: "Hold", detail: "Then press 1–4 to grab, 0 for the last result.") {
                        Picker("", selection: $model.hotKeyModifiers) {
                            ForEach(HotKeyModifiers.allCases) { modifiers in
                                Text(modifiers.symbols).tag(modifiers)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                }
            }

            VStack(spacing: 8) {
                SectionLabel("Keys")
                Card {
                    ForEach(Array(ExtractionMode.allCases.enumerated()), id: \.element) { index, mode in
                        shortcutRow(keys: model.shortcut(for: mode), title: "Grab · \(mode.displayName)", digit: index + 1)
                    }
                    shortcutRow(keys: "\(model.hotKeyModifiers.symbols)0", title: "Show the last result", digit: 0)
                }
                if !model.failedHotKeys.isEmpty {
                    Text("Another app already uses the keys marked “Taken”. Pick other modifier keys above.")
                        .font(Theme.caption).foregroundStyle(Theme.cloud)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func shortcutRow(keys: String, title: String, digit: Int) -> some View {
        HStack {
            Text(title).font(Theme.body).foregroundStyle(Theme.text)
            Spacer()
            if model.failedHotKeys.contains(digit) {
                Tag(text: "Taken", systemImage: "exclamationmark.triangle.fill", color: Theme.cloud)
            }
            KeyCap(text: keys)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

// MARK: - About

struct AboutPane: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "About", subtitle: "GrabGist \(version)")

            VStack(spacing: 8) {
                SectionLabel("Privacy")
                Card {
                    SettingRow(title: "Apple Vision and Ollama run on this Mac",
                               detail: "Screenshots stay in a private temporary folder and are deleted right after reading. The last one is kept in memory for 2 minutes so you can re-run it.") {
                        EmptyView()
                    }
                    SettingRow(title: "Claude Code sends the screenshot to Anthropic",
                               detail: "Only when you pick it for a mode or re-run with it.") {
                        EmptyView()
                    }
                }
            }

            VStack(spacing: 8) {
                SectionLabel("Command line")
                Card {
                    SettingRow(title: "grabgist", detail: cliPath) {
                        Button("Copy path") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cliPath, forType: .string)
                        }
                        .buttonStyle(.themed)
                    }
                }
            }

            VStack(spacing: 8) {
                SectionLabel("Reset")
                Card {
                    SettingRow(title: "Reset all settings", detail: "Engines, models, shortcuts and options go back to their defaults.") {
                        Button("Reset") { model.resetSettings() }.buttonStyle(.themed)
                    }
                }
            }
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private var cliPath: String {
        Bundle.main.url(forResource: "grabgist", withExtension: nil)?.path(percentEncoded: false)
            ?? "swift run grabgist"
    }
}
