import GrabGistCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Engine for each mode") {
                ForEach(Array(ExtractionMode.allCases.enumerated()), id: \.element) { index, mode in
                    Picker("\(mode.displayName)  (⌃⇧\(index + 1))", selection: engineBinding(for: mode)) {
                        ForEach(EngineID.allCases, id: \.self) { engine in
                            Text(label(for: engine)).tag(engine)
                        }
                    }
                }
                Toggle("If an AI engine fails, use Apple Vision instead", isOn: $model.settings.fallbackToVision)
                Toggle("Show the result window after each grab", isOn: $model.showResultWindow)
                TextField("Translate into", text: $model.settings.targetLanguage)
            }

            Section("Engine status") {
                ForEach(EngineID.allCases, id: \.self) { engine in
                    LabeledContent(engine.displayName) {
                        switch model.availability[engine] {
                        case .available: Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        case .unavailable(let reason): Text(reason).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        case nil: ProgressView().controlSize(.small)
                        }
                    }
                }
                Button("Check again") { Task { await model.refreshAvailability() } }
            }

            Section("Apple Vision") {
                Toggle("Correct spelling with a dictionary (turn off for code)", isOn: $model.settings.visionLanguageCorrection)
                Text("Gist and Translate use Apple Intelligence when it's on, otherwise the Ollama text model below (default llama3.2:3b).")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Ollama (local)") {
                TextField("Server", text: urlBinding)
                TextField("Vision model", text: $model.settings.ollama.visionModel)
                TextField("Text model", text: $model.settings.ollama.textModel)
            }

            Section("Claude Code (cloud, uses your subscription)") {
                TextField("claude path", text: claudePathBinding, prompt: Text("Find automatically"))
                TextField("Model", text: $model.settings.claude.model, prompt: Text("sonnet"))
                Toggle("Load my Claude Code settings (hooks, plugins)", isOn: $model.settings.claude.loadUserSettings)
                Text("Screenshots sent to Claude Code leave this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button("Reset to defaults") { model.resetSettings() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        .task(id: model.settings) { await model.refreshAvailability() }
    }

    private func label(for engine: EngineID) -> String {
        switch engine {
        case .appleVision: "Apple Vision (default)"
        case .ollama: "Ollama · \(model.settings.ollama.visionModel)"
        case .claudeCode: "Claude Code (cloud)"
        }
    }

    private func engineBinding(for mode: ExtractionMode) -> Binding<EngineID> {
        Binding(
            get: { model.settings.engine(for: mode) },
            set: { model.settings.setEngine($0, for: mode) }
        )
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
