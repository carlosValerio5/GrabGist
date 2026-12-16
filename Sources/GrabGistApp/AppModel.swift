import AppKit
import GrabGistCore
import Observation
import UniformTypeIdentifiers

/// App state: settings, the running extraction, and the last result.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var settings: EngineSettings {
        didSet { SettingsStore.save(settings) }
    }
    var showResultWindow: Bool {
        didSet { SettingsStore.userDefaults().set(showResultWindow, forKey: "showResultWindow") }
    }

    private(set) var isWorking = false
    private(set) var workingEngine: EngineID?
    private(set) var lastResult: ExtractionResult?
    private(set) var lastError: String?
    /// The result text; the user can edit it before copying.
    var resultText = ""
    private(set) var availability: [EngineID: EngineAvailability] = [:]

    private var lastImage: Data?
    private var lastMode: ExtractionMode = .raw
    private var task: Task<Void, Never>?
    private let resultPanel = ResultPanelController()

    private init() {
        settings = SettingsStore.load()
        let defaults = SettingsStore.userDefaults()
        showResultWindow = defaults.object(forKey: "showResultWindow") as? Bool ?? true
    }

    // MARK: Actions

    func grab(_ mode: ExtractionMode) {
        guard !isWorking else { return }
        guard ScreenCapture.hasPermission() || ScreenCapture.requestPermission() else {
            ScreenCapture.explainPermission()
            return
        }
        task = Task {
            do {
                guard let image = try await ScreenCapture.captureRegion() else { return } // cancelled
                await extract(image, mode: mode, engine: settings.engine(for: mode))
            } catch {
                present(error: "Screen capture failed: \(error.localizedDescription)")
            }
        }
    }

    func extractFromClipboard(_ mode: ExtractionMode) {
        let board = NSPasteboard.general
        guard let data = board.data(forType: .png) ?? board.data(forType: .tiff) else {
            present(error: "The clipboard doesn't contain an image.")
            return
        }
        start(data, mode: mode)
    }

    func openImage(_ mode: ExtractionMode) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        start(data, mode: mode)
    }

    func rerun(with engine: EngineID) {
        guard let image = lastImage, !isWorking else { return }
        task = Task { await extract(image, mode: lastMode, engine: engine) }
    }

    func cancel() {
        task?.cancel()
    }

    func copyResult() {
        copyToClipboard(resultText)
    }

    func showResult() {
        resultPanel.show(model: self)
    }

    func closeResult() {
        // Don't keep the screenshot in memory longer than needed.
        if !isWorking { lastImage = nil }
    }

    func refreshAvailability() async {
        let service = ExtractionService.live(settings: settings)
        for engine in EngineID.allCases {
            availability[engine] = await service.availability(of: engine)
        }
    }

    func resetSettings() {
        settings = .default
        showResultWindow = true
    }

    // MARK: Internals

    private func start(_ image: Data, mode: ExtractionMode) {
        guard !isWorking else { return }
        task = Task { await extract(image, mode: mode, engine: settings.engine(for: mode)) }
    }

    private func extract(_ image: Data, mode: ExtractionMode, engine: EngineID) async {
        isWorking = true
        workingEngine = engine
        lastImage = image
        lastMode = mode
        lastError = nil
        if showResultWindow { resultPanel.show(model: self) }
        defer {
            isWorking = false
            workingEngine = nil
        }

        let request = ExtractionRequest(imageData: image, mode: mode, targetLanguage: settings.targetLanguage)
        let service = ExtractionService.live(settings: settings)
        do {
            let result = try await service.extract(request, using: engine, fallbackToVision: settings.fallbackToVision)
            lastResult = result
            resultText = result.text
            copyToClipboard(result.text)
            if !showResultWindow { NSSound(named: "Pop")?.play() }
        } catch is CancellationError {
            lastError = "Cancelled."
        } catch {
            present(error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func present(error message: String) {
        lastError = message
        lastResult = nil
        resultPanel.show(model: self)
    }

    private func copyToClipboard(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }
}
