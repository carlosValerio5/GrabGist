import Foundation
import Testing
@testable import GrabGistCore

@Suite("Settings")
struct SettingsTests {
    @Test(arguments: ExtractionMode.allCases)
    func appleVisionIsTheDefaultForEveryMode(mode: ExtractionMode) {
        #expect(EngineSettings.default.engine(for: mode) == .appleVision)
    }

    @Test func roundTripsThroughJSON() throws {
        var settings = EngineSettings()
        settings.setEngine(.claudeCode, for: .gist)
        settings.ollama.visionModel = "qwen2.5vl:7b"
        let decoded = try JSONDecoder().decode(EngineSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }

    @Test func missingAndUnknownFieldsFallBackToDefaults() throws {
        let json = #"{"engines":{"raw":"ollama","gist":"some-future-engine"},"ollama":{"visionModel":"llava"}}"#
        let settings = try JSONDecoder().decode(EngineSettings.self, from: Data(json.utf8))
        #expect(settings.engine(for: .raw) == .ollama)
        #expect(settings.engine(for: .gist) == .appleVision)
        #expect(settings.ollama.visionModel == "llava")
        #expect(settings.ollama.textModel == OllamaConfig().textModel)
        #expect(settings.fallbackToVision)
    }

    @Test func storeSavesAndLoads() throws {
        let suite = "GrabGistTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(SettingsStore.load(from: defaults) == .default)

        var settings = EngineSettings()
        settings.setEngine(.ollama, for: .markdown)
        SettingsStore.save(settings, to: defaults)
        #expect(SettingsStore.load(from: defaults) == settings)
    }
}

@Suite("ExtractionService")
struct ExtractionServiceTests {
    private let request = ExtractionRequest(imageData: Data([1]), mode: .raw)

    @Test func usesTheChosenEngine() async throws {
        let service = ExtractionService(engines: [
            FakeExtractor(id: .appleVision, result: .success("vision")),
            FakeExtractor(id: .ollama, result: .success("ollama")),
        ])
        let result = try await service.extract(request, using: .ollama)
        #expect(result.text == "ollama")
        #expect(result.engine == .ollama)
        #expect(result.notes.isEmpty)
    }

    @Test func fallsBackToVisionWhenEngineUnavailable() async throws {
        let service = ExtractionService(engines: [
            FakeExtractor(id: .appleVision, result: .success("vision")),
            FakeExtractor(id: .claudeCode, availabilityResult: .unavailable("not signed in")),
        ])
        let result = try await service.extract(request, using: .claudeCode)
        #expect(result.text == "vision")
        #expect(result.engine == .appleVision)
        #expect(result.notes.first?.contains("not signed in") == true)
    }

    @Test func fallsBackToVisionWhenEngineFails() async throws {
        let service = ExtractionService(engines: [
            FakeExtractor(id: .appleVision, result: .success("vision")),
            FakeExtractor(id: .ollama, result: .failure(.timedOut(.ollama, seconds: 120))),
        ])
        let result = try await service.extract(request, using: .ollama)
        #expect(result.engine == .appleVision)
        #expect(result.notes.first?.contains("120 seconds") == true)
    }

    @Test func throwsWhenFallbackIsOff() async {
        let service = ExtractionService(engines: [
            FakeExtractor(id: .appleVision),
            FakeExtractor(id: .ollama, result: .failure(.engineFailed(.ollama, "boom"))),
        ])
        await #expect(throws: GrabGistError.engineFailed(.ollama, "boom")) {
            try await service.extract(request, using: .ollama, fallbackToVision: false)
        }
    }

    @Test func doesNotFallBackForInvalidImages() async {
        let service = ExtractionService(engines: [
            FakeExtractor(id: .appleVision, result: .success("vision")),
            FakeExtractor(id: .ollama, result: .failure(.invalidImage)),
        ])
        await #expect(throws: GrabGistError.invalidImage) {
            try await service.extract(request, using: .ollama)
        }
    }

    @Test func visionErrorsAreNotRetried() async {
        let service = ExtractionService(engines: [FakeExtractor(id: .appleVision, result: .failure(.noTextFound))])
        await #expect(throws: GrabGistError.noTextFound) {
            try await service.extract(request, using: .appleVision)
        }
    }

    @Test func liveServiceHasAllEngines() async {
        let service = ExtractionService.live(settings: .default)
        #expect(await service.availability(of: .appleVision) == .available)
    }
}
