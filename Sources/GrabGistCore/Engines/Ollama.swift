import Foundation

public struct OllamaConfig: Codable, Sendable, Equatable {
    public var baseURL: URL
    /// A model that can read images, for the Ollama engine.
    public var visionModel: String
    /// A text model, used after Apple Vision for Gist and Translate.
    public var textModel: String
    public var timeoutSeconds: Int
    public var maxImageDimension: Int

    public init(
        baseURL: URL = URL(string: "http://127.0.0.1:11434")!,
        visionModel: String = "gemma3:4b",
        textModel: String = "llama3.2:3b",
        timeoutSeconds: Int = 120,
        maxImageDimension: Int = 1600
    ) {
        self.baseURL = baseURL
        self.visionModel = visionModel
        self.textModel = textModel
        self.timeoutSeconds = timeoutSeconds
        self.maxImageDimension = maxImageDimension
    }

    public init(from decoder: any Decoder) throws {
        let defaults = OllamaConfig()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = try c.decodeIfPresent(URL.self, forKey: .baseURL) ?? defaults.baseURL
        visionModel = try c.decodeIfPresent(String.self, forKey: .visionModel) ?? defaults.visionModel
        textModel = try c.decodeIfPresent(String.self, forKey: .textModel) ?? defaults.textModel
        timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? defaults.timeoutSeconds
        maxImageDimension = try c.decodeIfPresent(Int.self, forKey: .maxImageDimension) ?? defaults.maxImageDimension
    }
}

public enum OllamaError: Error, Equatable, LocalizedError {
    case notRunning(URL)
    case server(String)
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .notRunning(let url): "Ollama isn't running at \(url.absoluteString). Start it with `ollama serve`."
        case .server(let message): "Ollama: \(message)"
        case .badResponse: "Ollama sent a response GrabGist could not read."
        }
    }
}

/// Body of an Ollama error response: {"error": "..."}.
private struct OllamaFailure: Decodable {
    let error: String
}

/// Minimal client for Ollama's local HTTP API.
public struct OllamaClient: Sendable {
    public var config: OllamaConfig
    private let transport: any HTTPTransport

    public init(config: OllamaConfig, transport: any HTTPTransport = URLSessionTransport()) {
        self.config = config
        self.transport = transport
    }

    public func installedModels() async throws -> [String] {
        struct Tags: Decodable { struct Model: Decodable { let name: String }; let models: [Model] }
        let data = try await send(path: "api/tags", body: Optional<String>.none, timeout: 5)
        guard let tags = try? JSONDecoder().decode(Tags.self, from: data) else { throw OllamaError.badResponse }
        return tags.models.map(\.name)
    }

    /// e.g. ["completion", "vision"] or ["completion", "tools", "thinking"].
    public func capabilities(of model: String) async throws -> Set<String> {
        struct Show: Decodable { let capabilities: [String]? }
        let data = try await send(path: "api/show", body: ["model": model], timeout: 10)
        guard let show = try? JSONDecoder().decode(Show.self, from: data) else { throw OllamaError.badResponse }
        return Set(show.capabilities ?? [])
    }

    public func isInstalled(_ model: String) async throws -> Bool {
        let installed = try await installedModels()
        return installed.contains { Self.name($0, matches: model) }
    }

    /// "gemma3" matches "gemma3:latest"; otherwise names must be equal.
    static func name(_ installed: String, matches wanted: String) -> Bool {
        installed == wanted || (!wanted.contains(":") && installed == wanted + ":latest")
    }

    /// How long Ollama keeps a model in memory after a request, so the next grab
    /// doesn't pay the load time again.
    static let keepAlive = "30m"

    /// - Parameter onPartial: when set, the reply is streamed and this receives the text so far.
    public func chat(
        model: String,
        prompt: String,
        images: [Data] = [],
        disableThinking: Bool = false,
        onPartial: PartialTextHandler? = nil
    ) async throws -> String {
        struct Message: Encodable { let role: String; let content: String; let images: [String]? }
        struct Options: Encodable { let temperature: Double }
        struct Body: Encodable {
            let model: String
            let messages: [Message]
            let stream: Bool
            let think: Bool?
            let keep_alive: String
            let options: Options
        }
        struct Reply: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message?
            let done: Bool?
            let error: String?
        }

        let body = Body(
            model: model,
            messages: [Message(role: "user", content: prompt, images: images.isEmpty ? nil : images.map { $0.base64EncodedString() })],
            stream: onPartial != nil,
            think: disableThinking ? false : nil,
            keep_alive: Self.keepAlive,
            options: Options(temperature: 0)
        )
        let request = try makeRequest(path: "api/chat", body: body, timeout: TimeInterval(config.timeoutSeconds))

        guard let onPartial else {
            let data = try await send(request)
            guard let reply = try? JSONDecoder().decode(Reply.self, from: data), let message = reply.message else {
                throw OllamaError.badResponse
            }
            return message.content
        }

        // Streamed: one JSON object per line, each with the next piece of the answer.
        let (lines, response) = try await perform { try await transport.lines(for: request) }
        var text = ""
        var failureBody = ""
        for try await line in lines {
            guard (200..<300).contains(response.statusCode) else {
                failureBody += line
                continue
            }
            guard !line.isEmpty else { continue }
            guard let chunk = try? JSONDecoder().decode(Reply.self, from: Data(line.utf8)) else {
                throw OllamaError.badResponse
            }
            if let error = chunk.error { throw OllamaError.server(error) }
            if let piece = chunk.message?.content, !piece.isEmpty {
                text += piece
                onPartial(text)
            }
            if chunk.done == true { break }
        }
        try check(response, body: Data(failureBody.utf8))
        return text
    }

    /// Loads a model into memory ahead of time, so the first grab is fast.
    public func preload(model: String) async throws {
        struct Body: Encodable { let model: String; let keep_alive: String }
        _ = try await send(makeRequest(path: "api/generate", body: Body(model: model, keep_alive: Self.keepAlive), timeout: 120))
    }

    private func send<Body: Encodable>(path: String, body: Body?, timeout: TimeInterval) async throws -> Data {
        try await send(makeRequest(path: path, body: body, timeout: timeout))
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await perform { try await transport.send(request) }
        try check(response, body: data)
        return data
    }

    private func makeRequest<Body: Encodable>(path: String, body: Body?, timeout: TimeInterval) throws -> URLRequest {
        var request = URLRequest(url: config.baseURL.appending(path: path), timeoutInterval: timeout)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        return request
    }

    /// Runs a transport call, turning "nothing is listening" into `notRunning`.
    private func perform<T>(_ call: () async throws -> T) async throws -> T {
        do {
            return try await call()
        } catch let error as URLError where [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost].contains(error.code) {
            throw OllamaError.notRunning(config.baseURL)
        }
    }

    private func check(_ response: HTTPURLResponse, body: Data) throws {
        guard (200..<300).contains(response.statusCode) else {
            let message = (try? JSONDecoder().decode(OllamaFailure.self, from: body))?.error ?? "HTTP \(response.statusCode)"
            throw OllamaError.server(message)
        }
    }
}

/// Engine: an Ollama vision model reads the screenshot directly.
public struct OllamaEngine: TextExtractor {
    public let id = EngineID.ollama
    private let client: OllamaClient

    public init(client: OllamaClient) {
        self.client = client
    }

    public func availability() async -> EngineAvailability {
        let model = client.config.visionModel
        do {
            guard try await client.isInstalled(model) else {
                return .unavailable("The model \(model) is not installed. Run `ollama pull \(model)`.")
            }
            guard try await client.capabilities(of: model).contains("vision") else {
                return .unavailable("The model \(model) can't read images. Pick a vision model such as gemma3 or qwen2.5vl.")
            }
            return .available
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }

    public func extract(_ request: ExtractionRequest) async throws -> EngineOutput {
        let model = client.config.visionModel
        let image = try ImagePreprocessor.pngData(from: request.imageData, maxDimension: client.config.maxImageDimension)
        let thinks = (try? await client.capabilities(of: model).contains("thinking")) ?? false
        let reply: String
        do {
            reply = try await client.chat(
                model: model,
                prompt: Prompts.imageInstructions(for: request),
                images: [image],
                disableThinking: thinks,
                onPartial: request.onPartialText
            )
        } catch let error as URLError where error.code == .timedOut {
            throw GrabGistError.timedOut(.ollama, seconds: client.config.timeoutSeconds)
        } catch let error as OllamaError {
            throw GrabGistError.engineFailed(.ollama, error.localizedDescription)
        }
        let text = OutputSanitizer.clean(reply, mode: request.mode)
        guard !text.isEmpty else { throw GrabGistError.noTextFound }
        return EngineOutput(text: text)
    }
}

/// Text model in Ollama, used after Apple Vision for Gist and Translate.
public struct OllamaTextModel: TextTransformer {
    private let client: OllamaClient

    public init(client: OllamaClient) {
        self.client = client
    }

    public var name: String { "Ollama (\(client.config.textModel))" }

    public func availability() async -> EngineAvailability {
        let model = client.config.textModel
        do {
            return try await client.isInstalled(model)
                ? .available
                : .unavailable("\(model) is not installed. Run `ollama pull \(model)`.")
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }

    public func transform(_ text: String, instructions: String) async throws -> String {
        try await transform(text, instructions: instructions, onPartial: nil)
    }

    public func transform(_ text: String, instructions: String, onPartial: PartialTextHandler?) async throws -> String {
        let model = client.config.textModel
        let thinks = (try? await client.capabilities(of: model).contains("thinking")) ?? false
        return try await client.chat(
            model: model,
            prompt: Prompts.textPrompt(instructions: instructions, ocrText: text),
            disableThinking: thinks,
            onPartial: onPartial
        )
    }
}
