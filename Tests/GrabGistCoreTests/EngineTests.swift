import Foundation
import Testing
@testable import GrabGistCore

@Suite("Apple Vision engine")
struct AppleVisionEngineTests {
    private let lines = [
        line("Item", x: 0.1, top: 0.1), line("Qty", x: 0.6, top: 0.1),
        line("Widget", x: 0.1, top: 0.15), line("2", x: 0.6, top: 0.15),
    ]

    @Test func rawModeReturnsLayoutText() async throws {
        let engine = AppleVisionEngine(recognizer: FakeRecognizer(lines: lines))
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        #expect(output.text == "Item\tQty\nWidget\t2")
    }

    @Test func markdownModeReturnsTable() async throws {
        let engine = AppleVisionEngine(recognizer: FakeRecognizer(lines: lines))
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .markdown))
        #expect(output.text.hasPrefix("| Item | Qty |"))
    }

    @Test func noTextThrows() async throws {
        let engine = AppleVisionEngine(recognizer: FakeRecognizer(lines: []))
        await #expect(throws: GrabGistError.noTextFound) {
            try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        }
    }

    @Test func invalidImageThrows() async {
        let engine = AppleVisionEngine(recognizer: FakeRecognizer(lines: lines))
        await #expect(throws: GrabGistError.invalidImage) {
            try await engine.extract(ExtractionRequest(imageData: Data("nope".utf8), mode: .raw))
        }
    }

    @Test func gistUsesFirstAvailableLanguageModel() async throws {
        let engine = AppleVisionEngine(recognizer: FakeRecognizer(lines: lines), languageModels: [
            FakeTransformer(name: "Off", availabilityResult: .unavailable("disabled")),
            FakeTransformer(name: "On", output: .success("Here is the gist:\nA short gist")),
        ])
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .gist))
        #expect(output.text == "A short gist")
        #expect(output.notes == ["Gist written by On."])
    }

    @Test func gistFallsBackToRecognizedTextWithANote() async throws {
        let engine = AppleVisionEngine(recognizer: FakeRecognizer(lines: lines), languageModels: [
            FakeTransformer(name: "Broken", output: .failure(.engineFailed(.ollama, "boom"))),
        ])
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .translate))
        #expect(output.text == "Item\tQty\nWidget\t2")
        #expect(output.notes.first?.contains("needs a language model") == true)
        #expect(output.notes.contains { $0.hasPrefix("Broken:") })
    }
}

@Suite("Ollama")
struct OllamaTests {
    private let tags = MockTransport.json(["models": [["name": "gemma3:4b"], ["name": "llama3.2:latest"]]])

    private func client(_ transport: MockTransport) -> OllamaClient {
        OllamaClient(config: OllamaConfig(visionModel: "gemma3:4b", textModel: "llama3.2"), transport: transport)
    }

    @Test func matchesLatestTag() {
        #expect(OllamaClient.name("llama3.2:latest", matches: "llama3.2"))
        #expect(!OllamaClient.name("llama3.2:1b", matches: "llama3.2"))
        #expect(OllamaClient.name("gemma3:4b", matches: "gemma3:4b"))
    }

    @Test func availableWhenVisionModelInstalled() async {
        let transport = MockTransport(["/api/tags": tags, "/api/show": MockTransport.json(["capabilities": ["completion", "vision"]])])
        #expect(await OllamaEngine(client: client(transport)).availability() == .available)
    }

    @Test func unavailableWhenModelMissing() async {
        let transport = MockTransport(["/api/tags": MockTransport.json(["models": []])])
        let availability = await OllamaEngine(client: client(transport)).availability()
        #expect(availability.reason?.contains("ollama pull gemma3:4b") == true)
    }

    @Test func unavailableWhenModelCannotSee() async {
        let transport = MockTransport(["/api/tags": tags, "/api/show": MockTransport.json(["capabilities": ["completion"]])])
        let availability = await OllamaEngine(client: client(transport)).availability()
        #expect(availability.reason?.contains("can't read images") == true)
    }

    @Test func unavailableWhenServerDown() async {
        let transport = MockTransport(["/api/tags": .failure(URLError(.cannotConnectToHost))])
        let availability = await OllamaEngine(client: client(transport)).availability()
        #expect(availability.reason?.contains("isn't running") == true)
    }

    @Test func sendsImageAndCleansReply() async throws {
        let transport = MockTransport([
            "/api/show": MockTransport.json(["capabilities": ["completion", "vision"]]),
            "/api/chat": MockTransport.json(["message": ["role": "assistant", "content": "Here is the text:\nHello"]]),
        ])
        let png = try samplePNG()
        let output = try await OllamaEngine(client: client(transport)).extract(ExtractionRequest(imageData: png, mode: .raw))
        #expect(output.text == "Hello")

        let body = try #require(transport.body(ofLastRequestTo: "/api/chat"))
        #expect(body["model"] as? String == "gemma3:4b")
        #expect(body["stream"] as? Bool == false)
        #expect(body["think"] == nil)
        let message = try #require((body["messages"] as? [[String: Any]])?.first)
        let image = try #require((message["images"] as? [String])?.first)
        #expect(Data(base64Encoded: image).flatMap(ImagePreprocessor.pixelSize) != nil)
    }

    @Test func disablesThinkingForThinkingModels() async throws {
        let transport = MockTransport([
            "/api/show": MockTransport.json(["capabilities": ["completion", "thinking"]]),
            "/api/chat": MockTransport.json(["message": ["content": "ok"]]),
        ])
        _ = try await OllamaTextModel(client: client(transport)).transform("text", instructions: "Gist it.")
        let body = try #require(transport.body(ofLastRequestTo: "/api/chat"))
        #expect(body["think"] as? Bool == false)
        let message = try #require((body["messages"] as? [[String: Any]])?.first)
        #expect(message["images"] == nil)
    }

    @Test func surfacesServerErrors() async throws {
        let transport = MockTransport([
            "/api/show": MockTransport.json(["capabilities": ["vision"]]),
            "/api/chat": MockTransport.json(["error": "model requires more system memory"], status: 500),
        ])
        await #expect(throws: GrabGistError.engineFailed(.ollama, "Ollama: model requires more system memory")) {
            try await OllamaEngine(client: client(transport)).extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        }
    }
}

@Suite("Claude Code")
struct ClaudeCodeEngineTests {
    private let locator = ExecutableLocator(
        searchDirectories: [URL(filePath: "/opt/fake/bin")],
        pathVariable: "",
        useLoginShell: false,
        isExecutable: { $0 == "/opt/fake/bin/claude" }
    )

    private func json(_ object: [String: Any]) -> ProcessOutput {
        ProcessOutput(status: 0, stdout: try! JSONSerialization.data(withJSONObject: object))
    }

    @Test func argumentsUseHeadlessModeAndNeverBare() {
        let arguments = ClaudeCodeEngine.arguments(prompt: "P", workspace: URL(filePath: "/tmp/w"), config: ClaudeCodeConfig(model: "haiku"))
        #expect(Array(arguments.prefix(2)) == ["-p", "P"])
        #expect(!arguments.contains("--bare"))
        for pair in [["--output-format", "json"], ["--model", "haiku"], ["--tools", "Read"], ["--add-dir", "/tmp/w"],
                     ["--setting-sources", "project,local"]] {
            #expect(arguments.indices.contains { Array(arguments[$0...].prefix(2)) == pair }, "missing \(pair)")
        }
        #expect(arguments.contains("--no-session-persistence"))
    }

    @Test func userSettingsCanBeLoaded() {
        let arguments = ClaudeCodeEngine.arguments(prompt: "P", workspace: URL(filePath: "/tmp/w"), config: ClaudeCodeConfig(loadUserSettings: true))
        #expect(!arguments.contains("--setting-sources"))
    }

    @Test func extractsResultAndCleansUp() async throws {
        let runner = MockRunner { _ in
            ProcessOutput(status: 0, stdout: Data(#"{"type":"result","subtype":"success","is_error":false,"result":"```\nHello\n```"}"#.utf8))
        }
        let engine = ClaudeCodeEngine(config: ClaudeCodeConfig(), runner: runner, locator: locator)
        let output = try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        #expect(output.text == "Hello")

        let call = try #require(runner.calls.first)
        #expect(call.executable.path() == "/opt/fake/bin/claude")
        #expect(call.filesInDirectory == [ClaudeCodeEngine.imageFileName])
        let prompt = call.arguments[1]
        #expect(prompt.contains(call.currentDirectory!.appending(path: ClaudeCodeEngine.imageFileName).path(percentEncoded: false)))
        // The screenshot folder is deleted afterwards.
        #expect(!FileManager.default.fileExists(atPath: call.currentDirectory!.path(percentEncoded: false)))
    }

    @Test func reportsErrorResults() async throws {
        let runner = MockRunner { _ in
            ProcessOutput(status: 1, stdout: Data(#"{"type":"result","subtype":"success","is_error":true,"result":"Credit balance too low"}"#.utf8))
        }
        let engine = ClaudeCodeEngine(config: ClaudeCodeConfig(), runner: runner, locator: locator)
        await #expect(throws: GrabGistError.engineFailed(.claudeCode, "Credit balance too low")) {
            try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        }
    }

    @Test func reportsNonJSONOutputUsingStderr() {
        let output = ProcessOutput(status: 1, stdout: Data(), stderr: Data("Invalid API key\n".utf8))
        #expect(throws: GrabGistError.engineFailed(.claudeCode, "Invalid API key")) {
            try ClaudeCodeEngine.parseResult(output)
        }
    }

    @Test func mapsTimeouts() async throws {
        let runner = MockRunner { _ in throw ProcessRunnerError.timedOut(seconds: 5) }
        let engine = ClaudeCodeEngine(config: ClaudeCodeConfig(timeoutSeconds: 5), runner: runner, locator: locator)
        await #expect(throws: GrabGistError.timedOut(.claudeCode, seconds: 5)) {
            try await engine.extract(ExtractionRequest(imageData: try samplePNG(), mode: .raw))
        }
    }

    @Test func unavailableWhenNotInstalled() async {
        let missing = ExecutableLocator(searchDirectories: [], pathVariable: "", useLoginShell: false, isExecutable: { _ in false })
        let engine = ClaudeCodeEngine(config: ClaudeCodeConfig(), runner: MockRunner { _ in ProcessOutput(status: 0, stdout: Data()) }, locator: missing)
        #expect(await engine.availability().reason?.contains("not found") == true)
    }

    @Test func unavailableWhenSignedOut() async {
        let runner = MockRunner { [self] _ in json(["loggedIn": false]) }
        let engine = ClaudeCodeEngine(config: ClaudeCodeConfig(), runner: runner, locator: locator)
        #expect(await engine.availability().reason?.contains("claude auth login") == true)
        #expect(runner.calls.first?.arguments == ["auth", "status", "--json"])
    }

    @Test func availableWhenSignedIn() async {
        let runner = MockRunner { [self] _ in json(["loggedIn": true]) }
        #expect(await ClaudeCodeEngine(config: ClaudeCodeConfig(), runner: runner, locator: locator).availability() == .available)
    }
}
