import Foundation

/// User choices. Saved as JSON; unknown or missing fields fall back to defaults
/// so settings from older versions still load.
public struct EngineSettings: Codable, Sendable, Equatable {
    /// Engine per mode, keyed by `ExtractionMode.rawValue`. Missing means Apple Vision.
    public var engines: [String: EngineID]
    public var ollama: OllamaConfig
    public var claude: ClaudeCodeConfig
    public var targetLanguage: String
    /// If the chosen AI engine fails, use Apple Vision instead of showing an error.
    public var fallbackToVision: Bool
    /// Apple Vision dictionary correction. Good for prose, can mangle code.
    public var visionLanguageCorrection: Bool

    public static let `default` = EngineSettings()

    public init(
        engines: [String: EngineID] = [:],
        ollama: OllamaConfig = OllamaConfig(),
        claude: ClaudeCodeConfig = ClaudeCodeConfig(),
        targetLanguage: String = "English",
        fallbackToVision: Bool = true,
        visionLanguageCorrection: Bool = true
    ) {
        self.engines = engines
        self.ollama = ollama
        self.claude = claude
        self.targetLanguage = targetLanguage
        self.fallbackToVision = fallbackToVision
        self.visionLanguageCorrection = visionLanguageCorrection
    }

    public init(from decoder: any Decoder) throws {
        let defaults = EngineSettings()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Decode engines leniently: an unknown engine name drops that entry, not the whole file.
        let rawEngines = try c.decodeIfPresent([String: String].self, forKey: .engines) ?? [:]
        engines = rawEngines.compactMapValues(EngineID.init(rawValue:))
        ollama = try c.decodeIfPresent(OllamaConfig.self, forKey: .ollama) ?? defaults.ollama
        claude = try c.decodeIfPresent(ClaudeCodeConfig.self, forKey: .claude) ?? defaults.claude
        targetLanguage = try c.decodeIfPresent(String.self, forKey: .targetLanguage) ?? defaults.targetLanguage
        fallbackToVision = try c.decodeIfPresent(Bool.self, forKey: .fallbackToVision) ?? defaults.fallbackToVision
        visionLanguageCorrection = try c.decodeIfPresent(Bool.self, forKey: .visionLanguageCorrection) ?? defaults.visionLanguageCorrection
    }

    public func engine(for mode: ExtractionMode) -> EngineID {
        engines[mode.rawValue] ?? .appleVision
    }

    public mutating func setEngine(_ engine: EngineID, for mode: ExtractionMode) {
        engines[mode.rawValue] = engine
    }
}

/// Picks the engine, runs it, and falls back to Apple Vision when it can't deliver.
public struct ExtractionService: Sendable {
    private let engines: [EngineID: any TextExtractor]

    public init(engines: [any TextExtractor]) {
        self.engines = Dictionary(engines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The real engines, configured from settings.
    public static func live(settings: EngineSettings) -> ExtractionService {
        let ollama = OllamaClient(config: settings.ollama)
        let vision = AppleVisionEngine(
            recognizer: VisionTextRecognizer(usesLanguageCorrection: settings.visionLanguageCorrection),
            languageModels: OnDeviceLanguageModels.apple() + [OllamaTextModel(client: ollama)]
        )
        return ExtractionService(engines: [
            vision,
            OllamaEngine(client: ollama),
            ClaudeCodeEngine(config: settings.claude),
        ])
    }

    public func availability(of engine: EngineID) async -> EngineAvailability {
        guard let extractor = engines[engine] else { return .unavailable("Not configured.") }
        return await extractor.availability()
    }

    public func extract(
        _ request: ExtractionRequest,
        using engineID: EngineID,
        fallbackToVision: Bool = true
    ) async throws -> ExtractionResult {
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let output = try await run(engineID, request)
            return ExtractionResult(text: output.text, engine: engineID, mode: request.mode,
                                    notes: output.notes, duration: clock.now - start)
        } catch is CancellationError {
            throw CancellationError()
        } catch GrabGistError.invalidImage {
            throw GrabGistError.invalidImage
        } catch {
            guard fallbackToVision, engineID != .appleVision else { throw error }
            let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            let output = try await run(.appleVision, request)
            return ExtractionResult(
                text: output.text,
                engine: .appleVision,
                mode: request.mode,
                notes: ["Used Apple Vision because \(engineID.displayName) could not finish. \(reason)"] + output.notes,
                duration: clock.now - start
            )
        }
    }

    private func run(_ engineID: EngineID, _ request: ExtractionRequest) async throws -> EngineOutput {
        guard let engine = engines[engineID] else {
            throw GrabGistError.engineUnavailable(engineID, "Not configured.")
        }
        if case .unavailable(let reason) = await engine.availability() {
            throw GrabGistError.engineUnavailable(engineID, reason)
        }
        return try await engine.extract(request)
    }
}
