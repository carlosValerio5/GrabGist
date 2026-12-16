import Foundation

/// Something that turns an image into text: Apple Vision, an Ollama model, Claude Code.
public protocol TextExtractor: Sendable {
    var id: EngineID { get }
    func availability() async -> EngineAvailability
    func extract(_ request: ExtractionRequest) async throws -> EngineOutput
}

/// A text-only language model that rewrites OCR output (gist, translation).
public protocol TextTransformer: Sendable {
    var name: String { get }
    func availability() async -> EngineAvailability
    /// - Parameters:
    ///   - text: OCR output.
    ///   - instructions: what to do with it, from `Prompts.textInstructions`.
    func transform(_ text: String, instructions: String) async throws -> String
    /// Same, reporting the answer so far while it is written. Models that can't
    /// stream use the default, which calls `onPartial` once at the end.
    func transform(_ text: String, instructions: String, onPartial: PartialTextHandler?) async throws -> String
}

extension TextTransformer {
    public func transform(_ text: String, instructions: String, onPartial: PartialTextHandler?) async throws -> String {
        let output = try await transform(text, instructions: instructions)
        onPartial?(output)
        return output
    }
}

/// OCR that returns positioned lines.
public protocol TextRecognizer: Sendable {
    func recognize(_ imageData: Data) async throws -> [RecognizedLine]
}
