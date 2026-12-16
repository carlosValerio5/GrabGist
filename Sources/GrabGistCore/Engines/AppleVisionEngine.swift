import Foundation
import Vision

public enum VisionRecognitionLevel: String, Sendable, Hashable {
    /// Best quality. Its model takes ~25s to load the first time an app (at a given
    /// path) uses it; macOS caches it after that.
    case accurate
    /// Lower quality, but loads instantly. Used while the accurate model warms up.
    case fast
}

/// Apple's on-device OCR (`VNRecognizeTextRequest`).
public struct VisionTextRecognizer: TextRecognizer, Hashable {
    public var level: VisionRecognitionLevel
    /// Fixes likely misreadings using a dictionary. Good for prose, can hurt code.
    public var usesLanguageCorrection: Bool
    /// BCP-47 codes ("en-US", "es-ES"), in priority order. Empty means detect automatically,
    /// which doubles the first-load time.
    public var recognitionLanguages: [String]

    public init(
        level: VisionRecognitionLevel = .accurate,
        usesLanguageCorrection: Bool = true,
        recognitionLanguages: [String] = []
    ) {
        self.level = level
        self.usesLanguageCorrection = usesLanguageCorrection
        self.recognitionLanguages = recognitionLanguages
    }

    public func recognize(_ imageData: Data) async throws -> [RecognizedLine] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = makeRequest()
                do {
                    try VNImageRequestHandler(data: imageData).perform([request])
                    let lines = (request.results ?? []).compactMap { observation -> RecognizedLine? in
                        guard let candidate = observation.topCandidates(1).first else { return nil }
                        return RecognizedLine(text: candidate.string, box: observation.boundingBox)
                    }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func makeRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level == .fast ? .fast : .accurate
        request.usesLanguageCorrection = usesLanguageCorrection
        if recognitionLanguages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = recognitionLanguages
        }
        return request
    }

    /// Languages the accurate recognizer supports, e.g. ["en-US", "fr-FR", ...].
    public static func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
    }
}

/// Picks Vision recognition languages from the user's preferred languages.
public enum VisionLanguages {
    /// Maps preferred languages ("es-MX", "en-GB", "zh-Hans-CN") to the closest supported
    /// Vision languages ("es-ES", "en-US", "zh-Hans"), keeping the user's order.
    /// Always returns at least one language.
    public static func choose(preferred: [String], supported: [String]) -> [String] {
        var chosen: [String] = []
        for identifier in preferred {
            guard let match = closest(to: identifier, in: supported), !chosen.contains(match) else { continue }
            chosen.append(match)
        }
        if chosen.isEmpty {
            chosen = [supported.first { $0.lowercased() == "en-us" } ?? supported.first ?? "en-US"]
        }
        return chosen
    }

    /// The languages to use for the current user (from System Settings → Language & Region).
    public static let forCurrentUser: [String] =
        choose(preferred: Locale.preferredLanguages, supported: VisionTextRecognizer.supportedLanguages())

    private static func closest(to identifier: String, in supported: [String]) -> String? {
        var parts = identifier.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
        // Try the full identifier, then drop the last part: zh-Hans-CN → zh-Hans → zh.
        while !parts.isEmpty {
            let candidate = parts.joined(separator: "-").lowercased()
            if let exact = supported.first(where: { $0.lowercased() == candidate }) { return exact }
            if let prefixed = supported.first(where: { $0.lowercased().hasPrefix(candidate + "-") }) { return prefixed }
            parts.removeLast()
        }
        return nil
    }
}

/// The default engine. Reads text with Apple Vision, rebuilds the layout, and
/// for Gist/Translate hands the text to the first on-device language model that works.
public struct AppleVisionEngine: TextExtractor {
    public let id = EngineID.appleVision
    private let recognizer: any TextRecognizer
    private let quickRecognizer: (any TextRecognizer)?
    private let isWarm: @Sendable () async -> Bool
    private let languageModels: [any TextTransformer]

    static let quickReadNote = "Quick read: full-accuracy recognition is still loading (first launch only), so small text may be less exact."

    /// - Parameters:
    ///   - quickRecognizer: used instead of `recognizer` while `isWarm` returns false.
    ///   - languageModels: tried in order for Gist and Translate.
    public init(
        recognizer: any TextRecognizer = VisionTextRecognizer(),
        quickRecognizer: (any TextRecognizer)? = nil,
        isWarm: @escaping @Sendable () async -> Bool = { true },
        languageModels: [any TextTransformer] = []
    ) {
        self.recognizer = recognizer
        self.quickRecognizer = quickRecognizer
        self.isWarm = isWarm
        self.languageModels = languageModels
    }

    public func availability() async -> EngineAvailability { .available }

    public func extract(_ request: ExtractionRequest) async throws -> EngineOutput {
        guard let size = ImagePreprocessor.pixelSize(of: request.imageData) else {
            throw GrabGistError.invalidImage
        }
        let clock = ContinuousClock()
        var notes: [String] = []
        var active = recognizer
        if let quickRecognizer, await !isWarm() {
            active = quickRecognizer
            notes.append(Self.quickReadNote)
        }

        var start = clock.now
        let lines = try await active.recognize(request.imageData)
        let recognizeTime = clock.now - start
        try Task.checkCancellation()

        start = clock.now
        let rows = LayoutAnalyzer.rows(from: lines, imageSize: size)
        guard !rows.isEmpty else { throw GrabGistError.noTextFound }
        let plain = PlainTextRenderer.render(rows)
        let text: String
        switch request.mode {
        case .raw, .gist, .translate: text = plain
        case .markdown: text = MarkdownRenderer.render(rows)
        }
        let timings = [Timing("recognize", recognizeTime), Timing("layout", clock.now - start)]

        switch request.mode {
        case .raw, .markdown:
            return EngineOutput(text: text, notes: notes, timings: timings)
        case .gist, .translate:
            start = clock.now
            var output = try await rewrite(plain, request: request)
            output.notes = notes + output.notes
            output.timings = timings + [Timing("language model", clock.now - start)]
            return output
        }
    }

    private func rewrite(_ text: String, request: ExtractionRequest) async throws -> EngineOutput {
        var problems: [String] = []
        let instructions = Prompts.textInstructions(for: request)
        for model in languageModels {
            if case .unavailable(let reason) = await model.availability() {
                problems.append("\(model.name): \(reason)")
                continue
            }
            do {
                let raw = try await model.transform(text, instructions: instructions, onPartial: request.onPartialText)
                let output = OutputSanitizer.clean(raw, mode: request.mode)
                if !output.isEmpty {
                    return EngineOutput(text: output, notes: ["\(request.mode.displayName) written by \(model.name)."])
                }
                problems.append("\(model.name) returned nothing")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                problems.append("\(model.name): \(error.localizedDescription)")
            }
        }
        var notes = ["\(request.mode.displayName) needs a language model and none could finish, so this is the recognized text. Turn on Apple Intelligence, or install a text model in Ollama."]
        notes += problems
        return EngineOutput(text: text, notes: notes)
    }
}
