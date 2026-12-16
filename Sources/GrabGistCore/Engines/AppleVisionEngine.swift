import Foundation
import Vision

/// Apple's on-device OCR (`VNRecognizeTextRequest`).
public struct VisionTextRecognizer: TextRecognizer {
    /// Fixes likely misreadings using a dictionary. Good for prose, can hurt code.
    public var usesLanguageCorrection: Bool
    /// BCP-47 codes ("en-US", "es-ES"). Empty means detect automatically.
    public var recognitionLanguages: [String]

    public init(usesLanguageCorrection: Bool = true, recognitionLanguages: [String] = []) {
        self.usesLanguageCorrection = usesLanguageCorrection
        self.recognitionLanguages = recognitionLanguages
    }

    public func recognize(_ imageData: Data) async throws -> [RecognizedLine] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = usesLanguageCorrection
                if recognitionLanguages.isEmpty {
                    request.automaticallyDetectsLanguage = true
                } else {
                    request.recognitionLanguages = recognitionLanguages
                }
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
}

/// The default engine. Reads text with Apple Vision, rebuilds the layout, and
/// for Gist/Translate hands the text to the first on-device language model that works.
public struct AppleVisionEngine: TextExtractor {
    public let id = EngineID.appleVision
    private let recognizer: any TextRecognizer
    private let languageModels: [any TextTransformer]

    /// - Parameter languageModels: tried in order for Gist and Translate.
    public init(recognizer: any TextRecognizer = VisionTextRecognizer(), languageModels: [any TextTransformer] = []) {
        self.recognizer = recognizer
        self.languageModels = languageModels
    }

    public func availability() async -> EngineAvailability { .available }

    public func extract(_ request: ExtractionRequest) async throws -> EngineOutput {
        guard let size = ImagePreprocessor.pixelSize(of: request.imageData) else {
            throw GrabGistError.invalidImage
        }
        let lines = try await recognizer.recognize(request.imageData)
        let rows = LayoutAnalyzer.rows(from: lines, imageSize: size)
        guard !rows.isEmpty else { throw GrabGistError.noTextFound }
        let plain = PlainTextRenderer.render(rows)

        switch request.mode {
        case .raw:
            return EngineOutput(text: plain)
        case .markdown:
            return EngineOutput(text: MarkdownRenderer.render(rows))
        case .gist, .translate:
            return try await rewrite(plain, request: request)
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
                let output = OutputSanitizer.clean(try await model.transform(text, instructions: instructions), mode: request.mode)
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
