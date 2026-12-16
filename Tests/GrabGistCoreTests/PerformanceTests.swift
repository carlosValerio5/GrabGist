import Foundation
import Synchronization
import Testing
@testable import GrabGistCore

@Suite("Vision languages")
struct VisionLanguageTests {
    let supported = ["en-US", "fr-FR", "es-ES", "pt-BR", "zh-Hans", "zh-Hant"]

    @Test func mapsRegionalVariantsToSupportedOnesInOrder() {
        #expect(VisionLanguages.choose(preferred: ["es-MX", "en-GB"], supported: supported) == ["es-ES", "en-US"])
    }

    @Test func keepsScriptsApart() {
        #expect(VisionLanguages.choose(preferred: ["zh-Hant-TW", "zh-Hans-CN"], supported: supported) == ["zh-Hant", "zh-Hans"])
    }

    @Test func dropsDuplicatesAndUnknowns() {
        #expect(VisionLanguages.choose(preferred: ["en-US", "xx-YY", "en-GB", "pt_PT"], supported: supported) == ["en-US", "pt-BR"])
    }

    @Test func fallsBackToEnglish() {
        #expect(VisionLanguages.choose(preferred: ["xx"], supported: supported) == ["en-US"])
        #expect(VisionLanguages.choose(preferred: [], supported: []) == ["en-US"])
    }
}

@Suite("Vision settings")
struct VisionSettingsTests {
    @Test func newFieldsDefaultToFixedSystemLanguages() throws {
        let old = try JSONDecoder().decode(EngineSettings.self, from: Data(#"{"visionLanguageCorrection":false}"#.utf8))
        #expect(old.visionDetectLanguage == false)
        #expect(old.visionLanguages.isEmpty)
        #expect(old.visionLanguageCorrection == false)
    }

    @Test func recognizerUsesSystemLanguagesByDefault() {
        let recognizer = EngineSettings().visionRecognizer(currentUserLanguages: ["es-ES", "en-US"])
        #expect(recognizer == VisionTextRecognizer(level: .accurate, usesLanguageCorrection: true, recognitionLanguages: ["es-ES", "en-US"]))
    }

    @Test func recognizerHonorsChosenLanguagesDetectionAndLevel() {
        var settings = EngineSettings(visionLanguages: ["fr-FR"])
        #expect(settings.visionRecognizer(level: .fast, currentUserLanguages: ["en-US"]).recognitionLanguages == ["fr-FR"])
        #expect(settings.visionRecognizer(level: .fast, currentUserLanguages: ["en-US"]).level == .fast)
        settings.visionDetectLanguage = true
        #expect(settings.visionRecognizer(currentUserLanguages: ["en-US"]).recognitionLanguages.isEmpty)
    }
}

@Suite("Quick read while warming")
struct QuickReadTests {
    let accurate = FakeRecognizer(lines: [line("accurate", x: 0.1, top: 0.1)])
    let quick = FakeRecognizer(lines: [line("quick", x: 0.1, top: 0.1)])

    @Test func usesTheQuickRecognizerUntilWarm() async throws {
        let engine = AppleVisionEngine(recognizer: accurate, quickRecognizer: quick, isWarm: { false })
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        #expect(output.text == "quick")
        #expect(output.notes == [AppleVisionEngine.quickReadNote])
    }

    @Test func usesTheAccurateRecognizerOnceWarm() async throws {
        let engine = AppleVisionEngine(recognizer: accurate, quickRecognizer: quick, isWarm: { true })
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        #expect(output.text == "accurate")
        #expect(output.notes.isEmpty)
    }

    @Test func reportsStepTimings() async throws {
        let engine = AppleVisionEngine(recognizer: accurate)
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .markdown))
        #expect(output.timings.map(\.step) == ["recognize", "layout"])
    }

    @Test func gistStreamsTheLanguageModelAnswer() async throws {
        let seen = Mutex<[String]>([])
        let engine = AppleVisionEngine(recognizer: accurate, languageModels: [FakeTransformer(output: .success("short"))])
        let request = ExtractionRequest(imageData: try samplePNG(), mode: .gist, onPartialText: { text in seen.withLock { $0.append(text) } })
        let output = try await engine.extract(request)
        #expect(output.text == "short")
        #expect(seen.withLock { $0 } == ["short"])
        #expect(output.timings.map(\.step) == ["recognize", "layout", "language model"])
    }
}

/// Takes a little while, so the warm-up can be observed in its `.warming` state.
struct SlowRecognizer: TextRecognizer, Hashable {
    var name = "slow"

    func recognize(_ imageData: Data) async throws -> [RecognizedLine] {
        try await Task.sleep(for: .milliseconds(50))
        return []
    }
}

@Suite("Vision warm-up")
struct WarmupTests {
    @Test func goesFromColdToWarmingToReady() async {
        let warmup = VisionWarmup()
        #expect(await warmup.state == .cold)
        await warmup.warm(SlowRecognizer())
        #expect(await warmup.state == .warming)
        await warmup.wait()
        #expect(await warmup.isReady)
    }

    @Test func warmingTheSameRecognizerAgainDoesNothing() async {
        let warmup = VisionWarmup()
        await warmup.warm(SlowRecognizer())
        await warmup.wait()
        await warmup.warm(SlowRecognizer())
        #expect(await warmup.state == .ready)
    }

    @Test func aNewConfigurationWarmsAgain() async {
        let warmup = VisionWarmup()
        await warmup.warm(SlowRecognizer(name: "a"))
        await warmup.wait()
        await warmup.warm(SlowRecognizer(name: "b"))
        #expect(await warmup.state == .warming)
        await warmup.wait()
        #expect(await warmup.isReady)
    }

    @Test func observersSeeEveryState() async {
        let warmup = VisionWarmup()
        let states = Mutex<[VisionWarmup.State]>([])
        await warmup.observe { state in states.withLock { $0.append(state) } }
        await warmup.warm(SlowRecognizer())
        await warmup.wait()
        #expect(states.withLock { $0 } == [.cold, .warming, .ready])
    }
}

/// Counts availability checks.
final class CountingExtractor: TextExtractor, @unchecked Sendable {
    let id: EngineID
    private let checks = Mutex(0)
    let availabilityResult: EngineAvailability

    init(id: EngineID, availability: EngineAvailability = .available) {
        self.id = id
        self.availabilityResult = availability
    }

    var checkCount: Int { checks.withLock { $0 } }

    func availability() async -> EngineAvailability {
        checks.withLock { $0 += 1 }
        return availabilityResult
    }

    func extract(_ request: ExtractionRequest) async throws -> EngineOutput {
        EngineOutput(text: "text")
    }
}

@Suite("Availability cache")
struct AvailabilityCacheTests {
    @Test func checksAnAvailableEngineOnceWhileFresh() async throws {
        let engine = CountingExtractor(id: .ollama)
        let service = ExtractionService(engines: [engine], availabilityCache: AvailabilityCache())
        let request = ExtractionRequest(imageData: try samplePNG(), mode: .raw)
        _ = try await service.extract(request, using: .ollama, fallbackToVision: false)
        _ = try await service.extract(request, using: .ollama, fallbackToVision: false)
        #expect(engine.checkCount == 1)
    }

    @Test func checksEveryTimeWithoutACache() async throws {
        let engine = CountingExtractor(id: .ollama)
        let service = ExtractionService(engines: [engine])
        let request = ExtractionRequest(imageData: try samplePNG(), mode: .raw)
        _ = try await service.extract(request, using: .ollama, fallbackToVision: false)
        _ = try await service.extract(request, using: .ollama, fallbackToVision: false)
        #expect(engine.checkCount == 2)
    }

    @Test func doesNotRememberAnUnavailableEngine() async throws {
        let engine = CountingExtractor(id: .ollama, availability: .unavailable("down"))
        let service = ExtractionService(engines: [engine], availabilityCache: AvailabilityCache())
        let request = ExtractionRequest(imageData: try samplePNG(), mode: .raw)
        for _ in 0..<2 {
            await #expect(throws: GrabGistError.self) {
                _ = try await service.extract(request, using: .ollama, fallbackToVision: false)
            }
        }
        #expect(engine.checkCount == 2)
    }

    @Test func expiresAfterTheTTL() async {
        let now = Mutex(ContinuousClock.now)
        let cache = AvailabilityCache(ttl: .seconds(60), now: { now.withLock { $0 } })
        await cache.record(.claudeCode, .available)
        #expect(await cache.isFresh(.claudeCode))
        now.withLock { $0 += .seconds(61) }
        #expect(await !cache.isFresh(.claudeCode))
    }
}

@Suite("Ollama streaming")
struct OllamaStreamingTests {
    let config = OllamaConfig(baseURL: URL(string: "http://ollama.test")!)

    static func ndjson(_ objects: [[String: Any]], status: Int = 200) -> Result<(Int, Data), URLError> {
        let lines = objects.map { String(decoding: try! JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }
        return .success((status, Data(lines.joined(separator: "\n").utf8)))
    }

    @Test func streamsPiecesAndReturnsTheWholeAnswer() async throws {
        let transport = MockTransport(["/api/chat": Self.ndjson([
            ["message": ["content": "Hel"], "done": false],
            ["message": ["content": "lo"], "done": false],
            ["message": ["content": ""], "done": true],
        ])])
        let client = OllamaClient(config: config, transport: transport)
        let partials = Mutex<[String]>([])
        let text = try await client.chat(model: "m", prompt: "p", onPartial: { text in partials.withLock { $0.append(text) } })
        #expect(text == "Hello")
        #expect(partials.withLock { $0 } == ["Hel", "Hello"])
        let body = try #require(transport.body(ofLastRequestTo: "/api/chat"))
        #expect(body["stream"] as? Bool == true)
        #expect(body["keep_alive"] as? String == "30m")
    }

    @Test func nonStreamingRequestsAlsoKeepTheModelLoaded() async throws {
        let transport = MockTransport(["/api/chat": MockTransport.json(["message": ["content": "hi"]])])
        let client = OllamaClient(config: config, transport: transport)
        #expect(try await client.chat(model: "m", prompt: "p") == "hi")
        let body = try #require(transport.body(ofLastRequestTo: "/api/chat"))
        #expect(body["stream"] as? Bool == false)
        #expect(body["keep_alive"] as? String == "30m")
    }

    @Test func anErrorInTheStreamIsReported() async throws {
        let transport = MockTransport(["/api/chat": Self.ndjson([["error": "model crashed"]])])
        let client = OllamaClient(config: config, transport: transport)
        await #expect(throws: OllamaError.server("model crashed")) {
            _ = try await client.chat(model: "m", prompt: "p", onPartial: { _ in })
        }
    }

    @Test func anHTTPErrorWhileStreamingIsReported() async throws {
        let transport = MockTransport(["/api/chat": Self.ndjson([["error": "model 'm' not found"]], status: 404)])
        let client = OllamaClient(config: config, transport: transport)
        await #expect(throws: OllamaError.server("model 'm' not found")) {
            _ = try await client.chat(model: "m", prompt: "p", onPartial: { _ in })
        }
    }

    @Test func preloadAsksOllamaToLoadTheModel() async throws {
        let transport = MockTransport(["/api/generate": MockTransport.json(["done": true])])
        try await OllamaClient(config: config, transport: transport).preload(model: "gemma3:4b")
        let body = try #require(transport.body(ofLastRequestTo: "/api/generate"))
        #expect(body["model"] as? String == "gemma3:4b")
        #expect(body["keep_alive"] as? String == "30m")
    }
}
