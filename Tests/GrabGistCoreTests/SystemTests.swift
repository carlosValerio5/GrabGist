import Foundation
import Synchronization
import Testing
@testable import GrabGistCore

@Suite("Process and files")
struct ProcessAndFileTests {
    @Test func runsAProcessAndCollectsOutput() async throws {
        let output = try await FoundationProcessRunner().run(
            URL(filePath: "/bin/sh"), arguments: ["-c", "echo out; echo err >&2; exit 3"],
            currentDirectory: nil, environment: nil, stdin: nil, timeout: .seconds(10)
        )
        #expect(output.status == 3)
        #expect(output.stdoutText == "out\n")
        #expect(output.stderrText == "err\n")
    }

    @Test func passesStdinThrough() async throws {
        let output = try await FoundationProcessRunner().run(
            URL(filePath: "/bin/cat"), arguments: [], currentDirectory: nil, environment: nil,
            stdin: Data("hello".utf8), timeout: .seconds(10)
        )
        #expect(output.stdoutText == "hello")
    }

    @Test func collectsLargeOutputWithoutDeadlock() async throws {
        let output = try await FoundationProcessRunner().run(
            URL(filePath: "/bin/sh"), arguments: ["-c", "head -c 1000000 /dev/zero"],
            currentDirectory: nil, environment: nil, stdin: nil, timeout: .seconds(10)
        )
        #expect(output.stdout.count == 1_000_000)
    }

    @Test func timesOut() async {
        await #expect(throws: ProcessRunnerError.timedOut(seconds: 1)) {
            try await FoundationProcessRunner().run(
                URL(filePath: "/bin/sleep"), arguments: ["10"], currentDirectory: nil,
                environment: nil, stdin: nil, timeout: .seconds(1)
            )
        }
    }

    @Test func locatorPrefersOverrideThenPathThenSearchDirectories() async {
        let executables: Set<String> = ["/custom/claude", "/path/bin/claude", "/search/claude"]
        let locator = ExecutableLocator(
            searchDirectories: [URL(filePath: "/search")], pathVariable: "/path/bin",
            useLoginShell: false, isExecutable: { executables.contains($0) }
        )
        #expect(await locator.locate("claude", override: "/custom/claude")?.path() == "/custom/claude")
        #expect(await locator.locate("claude", override: "/missing/claude") == nil)
        #expect(await locator.locate("claude")?.path() == "/path/bin/claude")
        let searchOnly = ExecutableLocator(searchDirectories: [URL(filePath: "/search")], pathVariable: "",
                                           useLoginShell: false, isExecutable: { executables.contains($0) })
        #expect(await searchOnly.locate("claude")?.path() == "/search/claude")
    }

    @Test func workspaceIsPrivateAndRemovable() throws {
        let workspace = try TemporaryWorkspace(prefix: "GrabGistTest")
        let file = try workspace.write(Data("secret".utf8), named: "a.png")
        let manager = FileManager.default
        let folderMode = try manager.attributesOfItem(atPath: workspace.url.path(percentEncoded: false))[.posixPermissions] as? Int
        let fileMode = try manager.attributesOfItem(atPath: file.path(percentEncoded: false))[.posixPermissions] as? Int
        #expect(folderMode == 0o700)
        #expect(fileMode == 0o600)
        workspace.remove()
        #expect(!manager.fileExists(atPath: workspace.url.path(percentEncoded: false)))
    }
}

@Suite("Images")
struct ImageTests {
    @Test func rendersAndMeasuresImages() throws {
        let png = try TextImageRenderer.png(lines: ["One", "Two"])
        let size = try #require(ImagePreprocessor.pixelSize(of: png))
        #expect(size.width > 50 && size.height > 50)
    }

    @Test func shrinksLargeImages() throws {
        let png = try TextImageRenderer.png(lines: [String(repeating: "wide ", count: 60)], fontSize: 40)
        let original = try #require(ImagePreprocessor.pixelSize(of: png))
        #expect(original.width > 800)
        let resized = try ImagePreprocessor.pngData(from: png, maxDimension: 800)
        let size = try #require(ImagePreprocessor.pixelSize(of: resized))
        #expect(max(size.width, size.height) == 800)
    }

    @Test func keepsSmallImagesAtFullSize() throws {
        let png = try TextImageRenderer.png(lines: ["Hi"])
        let original = ImagePreprocessor.pixelSize(of: png)
        #expect(ImagePreprocessor.pixelSize(of: try ImagePreprocessor.pngData(from: png, maxDimension: 4000)) == original)
    }

    @Test func rejectsNonImages() {
        #expect(ImagePreprocessor.pixelSize(of: Data("text".utf8)) == nil)
        #expect(throws: GrabGistError.invalidImage) { try ImagePreprocessor.pngData(from: Data("text".utf8), maxDimension: 100) }
    }
}

/// Real Apple Vision OCR on rendered images. Runs offline on any Mac.
@Suite("Apple Vision OCR (real)")
struct VisionOCRTests {
    @Test func readsRenderedText() async throws {
        let png = try TextImageRenderer.png(lines: ["GrabGist reads text", "Order 4821 ships Friday"])
        let output = try await AppleVisionEngine().extract(ExtractionRequest(imageData: png, mode: .raw))
        #expect(output.text == "GrabGist reads text\nOrder 4821 ships Friday")
    }

    @Test func rebuildsATableAsMarkdown() async throws {
        let png = try TextImageRenderer.png(lines: ["Item\tQty\tPrice", "Widget\t2\t19.99", "Gadget\t1\t5.00"])
        let output = try await AppleVisionEngine().extract(ExtractionRequest(imageData: png, mode: .markdown))
        #expect(output.text == """
        | Item | Qty | Price |
        | --- | --- | --- |
        | Widget | 2 | 19.99 |
        | Gadget | 1 | 5.00 |
        """)
    }
}

/// Calls the real Ollama and Claude Code. Opt in with GRABGIST_LIVE=1.
@Suite("Live engines", .enabled(if: ProcessInfo.processInfo.environment["GRABGIST_LIVE"] == "1"))
struct LiveEngineTests {
    private func png() throws -> Data {
        try TextImageRenderer.png(lines: ["The quick brown fox", "jumps over 13 lazy dogs"])
    }

    @Test func ollamaReadsText() async throws {
        let output = try await OllamaEngine(client: OllamaClient(config: OllamaConfig()))
            .extract(ExtractionRequest(imageData: try png(), mode: .raw))
        #expect(output.text.localizedCaseInsensitiveContains("quick brown fox"))
    }

    @Test func ollamaStreamsAGist() async throws {
        let pieces = Mutex(0)
        let engine = AppleVisionEngine(
            recognizer: VisionTextRecognizer(recognitionLanguages: ["en-US"]),
            languageModels: [OllamaTextModel(client: OllamaClient(config: OllamaConfig()))]
        )
        let request = ExtractionRequest(imageData: try png(), mode: .gist, onPartialText: { _ in pieces.withLock { $0 += 1 } })
        let output = try await engine.extract(request)
        #expect(!output.text.isEmpty)
        #expect(pieces.withLock { $0 } > 1, "the answer should arrive in several pieces")
    }

    @Test func claudeCodeReadsText() async throws {
        let output = try await ClaudeCodeEngine(config: ClaudeCodeConfig(model: "haiku"))
            .extract(ExtractionRequest(imageData: try png(), mode: .raw))
        #expect(output.text.localizedCaseInsensitiveContains("quick brown fox"))
    }
}
