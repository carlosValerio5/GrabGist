import Foundation

/// What the user wants back from a screenshot.
public enum ExtractionMode: String, CaseIterable, Codable, Sendable {
    /// The text exactly as it appears, layout preserved.
    case raw
    /// The text with structure (tables, lists, code) as Markdown.
    case markdown
    /// A short summary of what the text says.
    case gist
    /// The text translated into the target language.
    case translate

    public var displayName: String {
        switch self {
        case .raw: "Raw text"
        case .markdown: "Markdown"
        case .gist: "Gist"
        case .translate: "Translate"
        }
    }

    /// Gist and Translate need a language model on top of OCR.
    public var needsLanguageModel: Bool {
        self == .gist || self == .translate
    }
}

/// The engines that can turn an image into text.
public enum EngineID: String, CaseIterable, Codable, Sendable {
    case appleVision = "vision"
    case ollama
    case claudeCode = "claude"

    public var displayName: String {
        switch self {
        case .appleVision: "Apple Vision"
        case .ollama: "Ollama"
        case .claudeCode: "Claude Code"
        }
    }

    /// False when the image leaves the Mac.
    public var isLocal: Bool { self != .claudeCode }
}

public struct ExtractionRequest: Sendable {
    /// Encoded image (PNG, JPEG, TIFF, HEIC...).
    public var imageData: Data
    public var mode: ExtractionMode
    /// Language for `.translate`, in plain words ("English", "Spanish").
    public var targetLanguage: String
    /// Extra instructions appended to the model prompt.
    public var customInstructions: String?

    public init(
        imageData: Data,
        mode: ExtractionMode,
        targetLanguage: String = "English",
        customInstructions: String? = nil
    ) {
        self.imageData = imageData
        self.mode = mode
        self.targetLanguage = targetLanguage
        self.customInstructions = customInstructions
    }
}

/// What one engine produced, before the service adds timing.
public struct EngineOutput: Sendable, Equatable {
    public var text: String
    public var notes: [String]

    public init(text: String, notes: [String] = []) {
        self.text = text
        self.notes = notes
    }
}

public struct ExtractionResult: Sendable, Equatable {
    public var text: String
    /// The engine that actually produced the text (after any fallback).
    public var engine: EngineID
    public var mode: ExtractionMode
    /// Human-readable remarks, e.g. why a fallback happened.
    public var notes: [String]
    public var duration: Duration

    public init(text: String, engine: EngineID, mode: ExtractionMode, notes: [String], duration: Duration) {
        self.text = text
        self.engine = engine
        self.mode = mode
        self.notes = notes
        self.duration = duration
    }
}

public enum EngineAvailability: Sendable, Equatable {
    case available
    case unavailable(String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    public var reason: String? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }
}

public enum GrabGistError: Error, LocalizedError, Equatable {
    case invalidImage
    case noTextFound
    case engineUnavailable(EngineID, String)
    case engineFailed(EngineID, String)
    case timedOut(EngineID, seconds: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidImage:
            "The image could not be read."
        case .noTextFound:
            "No text was found in the image."
        case .engineUnavailable(let engine, let reason):
            "\(engine.displayName) is not available: \(reason)"
        case .engineFailed(let engine, let reason):
            "\(engine.displayName) failed: \(reason)"
        case .timedOut(let engine, let seconds):
            "\(engine.displayName) did not answer within \(seconds) seconds."
        }
    }
}
