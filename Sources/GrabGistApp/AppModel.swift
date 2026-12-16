import AppKit
import GrabGistCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// App state: settings, the running extraction, and the last result.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    enum Phase: Equatable {
        case idle
        case capturing
        case reading
    }

    var settings: EngineSettings {
        didSet { settingsChanged(from: oldValue) }
    }
    /// Open the result window after every grab. Off: only the toast shows.
    var openResultAfterGrab: Bool {
        didSet { defaults.set(openResultAfterGrab, forKey: Keys.openResult) }
    }
    var hotKeyModifiers: HotKeyModifiers {
        didSet {
            defaults.set(hotKeyModifiers.rawValue, forKey: Keys.modifiers)
            registerHotKeys()
        }
    }

    private(set) var phase: Phase = .idle
    private(set) var workingEngine: EngineID?
    private(set) var lastResult: ExtractionResult?
    private(set) var lastError: String?
    private(set) var lastMode: ExtractionMode = .raw
    /// The result text; the user can edit it before copying.
    var resultText = ""
    /// What a streaming model has written so far.
    private(set) var partialText = ""
    private(set) var availability: [EngineID: EngineAvailability] = [:]
    private(set) var visionState: VisionWarmup.State = .cold
    /// Digits whose shortcut another app already owns.
    private(set) var failedHotKeys: Set<Int> = []
    private(set) var hasScreenPermission = ScreenCapture.hasPermission()
    /// The user asked for permission this session, so a restart may be needed to pick it up.
    private(set) var permissionRequested = false

    var isWorking: Bool { phase != .idle }
    /// Debug screenshots (-GrabGistPreview): keep the sample state steady.
    @ObservationIgnored private(set) var isPreview = false
    var hasLastImage: Bool { lastImage != nil }

    /// Kept only for re-running; dropped 2 minutes after a grab unless the result window is open.
    private var lastImage: Data?
    private var imageExpiry: Task<Void, Never>?
    private var task: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var permissionWatch: Task<Void, Never>?
    private let warmup: VisionWarmup
    private var availabilityCache: AvailabilityCache
    private var service: ExtractionService
    private let defaults = SettingsStore.userDefaults()
    let resultPanel = ResultPanelController()
    let toast = ToastController()

    static let imageRetention: Duration = .seconds(120)

    private enum Keys {
        static let openResult = "openResultAfterGrab"
        static let modifiers = "hotKeyModifiers"
        static let launched = "hasLaunchedBefore"
    }

    private init() {
        let settings = SettingsStore.load()
        self.settings = settings
        openResultAfterGrab = defaults.object(forKey: Keys.openResult) as? Bool ?? false
        hotKeyModifiers = HotKeyModifiers(rawValue: defaults.string(forKey: Keys.modifiers) ?? "") ?? .controlShift
        let warmup = VisionWarmup()
        let cache = AvailabilityCache()
        self.warmup = warmup
        availabilityCache = cache
        service = ExtractionService.live(settings: settings, warmup: warmup, availabilityCache: cache)
    }

    // MARK: Launch

    /// Called once at launch. Returns true if the main window should open (first run,
    /// or nothing works yet because Screen Recording isn't allowed).
    func start() -> Bool {
        registerHotKeys()
        Task {
            await warmup.observe { state in
                Task { @MainActor in
                    if !AppModel.shared.isPreview { AppModel.shared.visionState = state }
                }
            }
            await warmup.warm(settings.visionRecognizer())
        }
        Task { await refreshAvailability() }
        let firstRun = !defaults.bool(forKey: Keys.launched)
        defaults.set(true, forKey: Keys.launched)
        if !hasScreenPermission { watchPermission() }
        return firstRun || !hasScreenPermission
    }

    func registerHotKeys() {
        let center = HotKeyCenter.shared
        center.unregisterAll()
        var failed: Set<Int> = []
        for (index, mode) in ExtractionMode.allCases.enumerated() {
            let digit = index + 1
            if !center.register(digit: digit, modifiers: hotKeyModifiers, action: { AppModel.shared.grab(mode) }) {
                failed.insert(digit)
            }
        }
        if !center.register(digit: 0, modifiers: hotKeyModifiers, action: { AppModel.shared.showResult() }) {
            failed.insert(0)
        }
        failedHotKeys = failed
    }

    func shortcut(for mode: ExtractionMode) -> String {
        let index = ExtractionMode.allCases.firstIndex(of: mode) ?? 0
        return "\(hotKeyModifiers.symbols)\(index + 1)"
    }

    // MARK: Actions

    func grab(_ mode: ExtractionMode) {
        guard phase == .idle else {
            toast.show(.info("Still reading the last grab…"))
            return
        }
        guard ensurePermission() else { return }
        preloadModels(for: mode)
        phase = .capturing
        task = Task {
            do {
                guard let image = try await ScreenCapture.captureRegion() else { // Escape pressed
                    phase = .idle
                    return
                }
                await extract(image, mode: mode, engine: settings.engine(for: mode))
            } catch {
                phase = .idle
                present(error: "Screen capture failed: \(error.localizedDescription)")
            }
        }
    }

    func extractFromClipboard(_ mode: ExtractionMode) {
        guard let data = Self.clipboardImage() else {
            present(error: "The clipboard doesn't contain an image or an image file.")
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

    /// Runs the last screenshot again, in another mode and/or with another engine.
    func rerun(mode: ExtractionMode? = nil, engine: EngineID? = nil) {
        guard phase == .idle else { return }
        guard let image = lastImage else {
            toast.show(.info("The screenshot is gone (kept for 2 minutes). Grab again."))
            return
        }
        let mode = mode ?? lastMode
        let engine = engine ?? settings.engine(for: mode)
        task = Task { await extract(image, mode: mode, engine: engine) }
    }

    func cancel() {
        task?.cancel()
    }

    func copyResult() {
        copyToClipboard(resultText)
        toast.show(.done(title: "Copied", detail: Self.wordCount(resultText)))
    }

    func showResult() {
        guard lastResult != nil || lastError != nil || isWorking else {
            toast.show(.info("Nothing grabbed yet. Press \(shortcut(for: .raw)) to start."))
            return
        }
        resultPanel.show(model: self)
    }

    func resultClosed() {
        // Don't keep the screenshot once nobody can re-run it.
        if !isWorking { lastImage = nil }
    }

    // MARK: Permission

    /// True if capture can go ahead; otherwise asks for permission and shows the main window.
    private func ensurePermission() -> Bool {
        if hasScreenPermission { return true }
        hasScreenPermission = ScreenCapture.hasPermission()
        if hasScreenPermission { return true }
        requestScreenPermission()
        AppWindows.shared.showMain(.general)
        return false
    }

    func requestScreenPermission() {
        permissionRequested = true
        if !ScreenCapture.requestPermission() {
            ScreenCapture.openPrivacySettings()
        }
        watchPermission()
    }

    /// Notices when the user allows Screen Recording in System Settings.
    private func watchPermission() {
        guard permissionWatch == nil else { return }
        permissionWatch = Task {
            while !Task.isCancelled, !ScreenCapture.hasPermission() {
                try? await Task.sleep(for: .seconds(1.5))
            }
            hasScreenPermission = ScreenCapture.hasPermission()
            permissionWatch = nil
        }
    }

    /// macOS often applies a new Screen Recording permission only after a relaunch.
    func restart() {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", Bundle.main.bundleURL.path(percentEncoded: false)]
        try? process.run()
        NSApp.terminate(nil)
    }

    // MARK: Engines

    func refreshAvailability(_ engines: [EngineID] = EngineID.allCases) async {
        for engine in engines {
            availability[engine] = nil
        }
        let service = service
        for engine in engines {
            availability[engine] = await service.availability(of: engine)
        }
    }

    func resetSettings() {
        settings = .default
        openResultAfterGrab = false
        hotKeyModifiers = .controlShift
    }

    private func settingsChanged(from old: EngineSettings) {
        guard settings != old else { return }
        SettingsStore.save(settings)
        var changed: [EngineID] = []
        if settings.ollama != old.ollama { changed.append(.ollama) }
        if settings.claude != old.claude { changed.append(.claudeCode) }
        if !changed.isEmpty { availabilityCache = AvailabilityCache() }
        service = ExtractionService.live(settings: settings, warmup: warmup, availabilityCache: availabilityCache)

        let recognizer = settings.visionRecognizer()
        if recognizer != old.visionRecognizer() {
            Task { await warmup.warm(recognizer) }
        }
        // Wait for typing to pause, then re-check only the engines whose setup changed.
        if !changed.isEmpty {
            refreshTask?.cancel()
            refreshTask = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                await refreshAvailability(changed)
            }
        }
    }

    /// Loads the Ollama model a grab will need while the user is still selecting.
    private func preloadModels(for mode: ExtractionMode) {
        let engine = settings.engine(for: mode)
        let model: String?
        switch engine {
        case .ollama: model = settings.ollama.visionModel
        case .appleVision where mode.needsLanguageModel && OnDeviceLanguageModels.apple().isEmpty:
            model = settings.ollama.textModel
        default: model = nil
        }
        guard let model else { return }
        let client = OllamaClient(config: settings.ollama)
        Task.detached(priority: .utility) { try? await client.preload(model: model) }
    }

    // MARK: Internals

    private func start(_ image: Data, mode: ExtractionMode) {
        guard phase == .idle else {
            toast.show(.info("Still reading the last grab…"))
            return
        }
        task = Task { await extract(image, mode: mode, engine: settings.engine(for: mode)) }
    }

    private func extract(_ image: Data, mode: ExtractionMode, engine: EngineID) async {
        phase = .reading
        workingEngine = engine
        lastImage = image
        lastMode = mode
        lastError = nil
        partialText = ""
        imageExpiry?.cancel()
        toast.show(.working(title: workingTitle(mode: mode, engine: engine), detail: engine.displayName))
        if openResultAfterGrab { resultPanel.show(model: self) }
        defer {
            phase = .idle
            workingEngine = nil
            scheduleImageExpiry()
        }

        let request = ExtractionRequest(
            imageData: image,
            mode: mode,
            targetLanguage: settings.targetLanguage,
            onPartialText: { text in
                Task { @MainActor in
                    let model = AppModel.shared
                    if model.phase == .reading, text.count >= model.partialText.count { model.partialText = text }
                }
            }
        )
        do {
            let result = try await service.extract(request, using: engine, fallbackToVision: settings.fallbackToVision)
            lastResult = result
            resultText = result.text
            copyToClipboard(result.text)
            let warning = result.engine != engine || result.notes.contains { $0.hasPrefix("Quick read") }
            toast.show(.done(
                title: "Copied",
                detail: "\(Self.wordCount(result.text)) · \(Self.format(result.duration))",
                warning: warning ? (result.engine != engine ? "Used \(result.engine.displayName)" : "Quick read") : nil
            ))
        } catch is CancellationError {
            toast.show(.info("Cancelled"))
        } catch {
            present(error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func workingTitle(mode: ExtractionMode, engine: EngineID) -> String {
        switch mode {
        case .raw, .markdown: visionState == .ready || engine != .appleVision ? "Reading…" : "Quick read…"
        case .gist: "Writing gist…"
        case .translate: "Translating…"
        }
    }

    private func scheduleImageExpiry() {
        imageExpiry?.cancel()
        imageExpiry = Task {
            try? await Task.sleep(for: Self.imageRetention)
            guard !Task.isCancelled, !resultPanel.isVisible, phase == .idle else { return }
            lastImage = nil
        }
    }

    private func present(error message: String) {
        lastError = message
        lastResult = nil
        toast.show(.error(message))
    }

    private func copyToClipboard(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    /// Image data on the clipboard, or the contents of a copied image file.
    static func clipboardImage(_ board: NSPasteboard = .general) -> Data? {
        if let data = board.data(forType: .png) ?? board.data(forType: .tiff) {
            return data
        }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        guard let url = (board.readObjects(forClasses: [NSURL.self], options: options) as? [URL])?.first else {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    static func wordCount(_ text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).count
        return words == 1 ? "1 word" : "\(words) words"
    }

    static func format(_ duration: Duration) -> String {
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        return seconds < 1 ? String(format: "%.0f ms", seconds * 1000) : String(format: "%.1f s", seconds)
    }

    #if DEBUG
    @ObservationIgnored private var previewPanel: NSPanel?

    /// Debug builds only: `GrabGistApp -GrabGistPreview general|engines|shortcuts|about|result|result-markdown|menu|toast|toast-hold`
    /// opens a screen with sample data, for checking the design without clicking through.
    func showPreview(_ name: String) {
        isPreview = true
        visionState = .ready
        let sample = "Q4 launch plan\n\nRegion\tRevenue\tGrowth\nNorth\t$1.20M\t+12%\nSouth\t$0.98M\t+8%\nWest\t$1.46M\t+17%\n\n- Ship the menu bar app on Dec 18\n- Move pricing review to January"
        lastResult = ExtractionResult(text: sample, engine: .appleVision, mode: .raw, notes: [], duration: .milliseconds(184),
                                      timings: [Timing("recognize", .milliseconds(182)), Timing("layout", .milliseconds(1))])
        resultText = sample
        lastImage = Data([0])
        switch name {
        case "result": resultPanel.show(model: self)
        case "result-markdown":
            let markdown = """
            ## Q4 launch plan

            | Region | Revenue | Growth |
            |---|---|---|
            | North | $1.20M | +12% |
            | South | $0.98M | +8% |
            | West | $1.46M | +17% |

            - Ship the menu bar app on **Dec 18**
            - Move pricing review to January
            - Keep Apple Vision as the default engine
            """
            lastResult = ExtractionResult(text: markdown, engine: .appleVision, mode: .markdown, notes: [],
                                          duration: .milliseconds(191),
                                          timings: [Timing("recognize", .milliseconds(189)), Timing("layout", .milliseconds(1))])
            resultText = markdown
            lastMode = .markdown
            resultPanel.show(model: self)
        case "toast-hold": toast.show(.done(title: "Copied", detail: "56 words · 191 ms"), sticky: true)
        case "toast": toast.show(.done(title: "Copied", detail: "24 words · 184 ms"))
        case "toast-working": toast.show(.working(title: "Writing gist…", detail: "Apple Vision"))
        case "toast-error": toast.show(.error("Ollama isn't running at http://127.0.0.1:11434."))
        case "menu":
            let panel = NSPanel(contentRect: NSRect(x: 200, y: 400, width: 300, height: 380), styleMask: [.borderless],
                                backing: .buffered, defer: false)
            panel.contentView = NSHostingView(rootView: MenuPopover(model: self))
            panel.setContentSize(NSSize(width: 300, height: 360))
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.orderFrontRegardless()
            previewPanel = panel
        default: AppWindows.shared.showMain(Pane(rawValue: name) ?? .general)
        }
        // Captures for the README need 2x pixels: move everything to a Retina screen.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            Self.moveVisibleWindowsToSharpestScreen()
        }
    }

    private static func moveVisibleWindowsToSharpestScreen() {
        guard let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) else { return }
        let frame = screen.visibleFrame
        for window in NSApp.windows where window.isVisible && window.frame.width > 40 {
            let size = window.frame.size
            let y = window.level == .statusBar ? frame.minY + 72 : frame.midY - size.height / 2
            window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: y))
        }
    }
    #endif
}
