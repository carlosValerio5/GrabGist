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
    /// Let Vision detect the language. Slower (its first load takes twice as long);
    /// otherwise Vision reads `visionLanguages`.
    public var visionDetectLanguage: Bool
    /// Vision languages in priority order ("en-US", "es-ES"). Empty means the user's
    /// preferred languages from System Settings.
    public var visionLanguages: [String]

    public static let `default` = EngineSettings()

    public init(
        engines: [String: EngineID] = [:],
        ollama: OllamaConfig = OllamaConfig(),
        claude: ClaudeCodeConfig = ClaudeCodeConfig(),
        targetLanguage: String = "English",
        fallbackToVision: Bool = true,
        visionLanguageCorrection: Bool = true,
        visionDetectLanguage: Bool = false,
        visionLanguages: [String] = []
    ) {
        self.engines = engines
        self.ollama = ollama
        self.claude = claude
        self.targetLanguage = targetLanguage
        self.fallbackToVision = fallbackToVision
        self.visionLanguageCorrection = visionLanguageCorrection
        self.visionDetectLanguage = visionDetectLanguage
        self.visionLanguages = visionLanguages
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
        visionDetectLanguage = try c.decodeIfPresent(Bool.self, forKey: .visionDetectLanguage) ?? defaults.visionDetectLanguage
        visionLanguages = try c.decodeIfPresent([String].self, forKey: .visionLanguages) ?? defaults.visionLanguages
    }

    /// The Vision recognizer these settings describe. Warm-up and extraction must use
    /// the same configuration, or the warm-up loads the wrong model.
    public func visionRecognizer(
        level: VisionRecognitionLevel = .accurate,
        currentUserLanguages: @autoclosure () -> [String] = VisionLanguages.forCurrentUser
    ) -> VisionTextRecognizer {
        let languages = visionDetectLanguage ? [] : (visionLanguages.isEmpty ? currentUserLanguages() : visionLanguages)
        return VisionTextRecognizer(level: level, usesLanguageCorrection: visionLanguageCorrection, recognitionLanguages: languages)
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
    private let availabilityCache: AvailabilityCache?

    /// - Parameter availabilityCache: skips re-checking engines that were available recently.
    public init(engines: [any TextExtractor], availabilityCache: AvailabilityCache? = nil) {
        self.engines = Dictionary(engines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.availabilityCache = availabilityCache
    }

    /// The real engines, configured from settings.
    /// - Parameter warmup: when given, Vision reads with its fast model until the
    ///   accurate one has loaded.
    public static func live(
        settings: EngineSettings,
        warmup: VisionWarmup? = nil,
        availabilityCache: AvailabilityCache? = nil
    ) -> ExtractionService {
        let ollama = OllamaClient(config: settings.ollama)
        let recognizer = settings.visionRecognizer()
        let vision = AppleVisionEngine(
            recognizer: recognizer,
            quickRecognizer: warmup == nil ? nil : settings.visionRecognizer(level: .fast),
            isWarm: { await warmup?.isReady ?? true },
            languageModels: OnDeviceLanguageModels.apple() + [OllamaTextModel(client: ollama)]
        )
        return ExtractionService(engines: [
            vision,
            OllamaEngine(client: ollama),
            ClaudeCodeEngine(config: settings.claude),
        ], availabilityCache: availabilityCache)
    }

    /// Checks the engine now (never cached), and records the answer for later grabs.
    public func availability(of engine: EngineID) async -> EngineAvailability {
        guard let extractor = engines[engine] else { return .unavailable("Not configured.") }
        let result = await extractor.availability()
        await availabilityCache?.record(engine, result)
        return result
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
                                    notes: output.notes, duration: clock.now - start, timings: output.timings)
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
                duration: clock.now - start,
                timings: output.timings
            )
        }
    }

    private func run(_ engineID: EngineID, _ request: ExtractionRequest) async throws -> EngineOutput {
        guard let engine = engines[engineID] else {
            throw GrabGistError.engineUnavailable(engineID, "Not configured.")
        }
        if await availabilityCache?.isFresh(engineID) != true {
            if case .unavailable(let reason) = await availability(of: engineID) {
                throw GrabGistError.engineUnavailable(engineID, reason)
            }
        }
        return try await engine.extract(request)
    }
}
