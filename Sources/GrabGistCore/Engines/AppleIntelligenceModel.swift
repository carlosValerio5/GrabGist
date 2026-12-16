// Apple's on-device language model (FoundationModels, macOS 26+). Compiled only
// when the SDK has it; the Command Line Tools for macOS 15 do not.
#if canImport(FoundationModels)
import Foundation
import FoundationModels

@available(macOS 26.0, *)
public struct AppleIntelligenceModel: TextTransformer {
    public let name = "Apple Intelligence"

    public init() {}

    public func availability() async -> EngineAvailability {
        if case .unavailable(let reason) = SystemLanguageModel.default.availability {
            return .unavailable("Apple Intelligence is unavailable (\(reason)).")
        }
        return .available
    }

    public func transform(_ text: String, instructions: String) async throws -> String {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: Prompts.textPrompt(instructions: instructions, ocrText: text))
        return response.content
    }
}
#endif

public enum OnDeviceLanguageModels {
    /// Apple's model when this build and Mac support it, otherwise nothing.
    public static func apple() -> [any TextTransformer] {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return [AppleIntelligenceModel()]
        }
        #endif
        return []
    }
}
