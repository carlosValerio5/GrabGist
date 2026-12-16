import Foundation
@testable import GrabGistCore

/// Records HTTP requests and answers from a table keyed by URL path.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: Result<(Int, Data), URLError>]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [String: Result<(Int, Data), URLError>]) {
        self.responses = responses
    }

    static func json(_ object: Any, status: Int = 200) -> Result<(Int, Data), URLError> {
        .success((status, try! JSONSerialization.data(withJSONObject: object)))
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path()
        let response: Result<(Int, Data), URLError>? = lock.withLock {
            requests.append(request)
            return responses[path]
        }
        guard let response else { throw URLError(.fileDoesNotExist) }
        let (status, data) = try response.get()
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func body(ofLastRequestTo path: String) -> [String: Any]? {
        let request = lock.withLock { requests.last { $0.url!.path() == path } }
        guard let data = request?.httpBody else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

/// Records process launches and answers with a closure.
final class MockRunner: ProcessRunning, @unchecked Sendable {
    struct Call {
        let executable: URL
        let arguments: [String]
        let currentDirectory: URL?
        /// Files in the working directory at launch time.
        let filesInDirectory: [String]
    }

    private let lock = NSLock()
    private(set) var calls: [Call] = []
    private let handler: @Sendable ([String]) throws -> ProcessOutput

    init(_ handler: @escaping @Sendable ([String]) throws -> ProcessOutput) {
        self.handler = handler
    }

    func run(_ executable: URL, arguments: [String], currentDirectory: URL?, environment: [String: String]?,
             stdin: Data?, timeout: Duration) async throws -> ProcessOutput {
        let files = currentDirectory.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path(percentEncoded: false)) } ?? []
        lock.withLock {
            calls.append(Call(executable: executable, arguments: arguments, currentDirectory: currentDirectory, filesInDirectory: files))
        }
        return try handler(arguments)
    }
}

struct FakeExtractor: TextExtractor {
    let id: EngineID
    var availabilityResult: EngineAvailability = .available
    var result: Result<String, GrabGistError> = .success("text")

    func availability() async -> EngineAvailability { availabilityResult }

    func extract(_ request: ExtractionRequest) async throws -> EngineOutput {
        EngineOutput(text: try result.get())
    }
}

struct FakeTransformer: TextTransformer {
    var name = "Fake model"
    var availabilityResult: EngineAvailability = .available
    var output: Result<String, GrabGistError> = .success("rewritten")

    func availability() async -> EngineAvailability { availabilityResult }

    func transform(_ text: String, instructions: String) async throws -> String {
        try output.get()
    }
}

struct FakeRecognizer: TextRecognizer {
    var lines: [RecognizedLine]

    func recognize(_ imageData: Data) async throws -> [RecognizedLine] { lines }
}

/// A line box in normalized coordinates, from top-left style numbers (y counted from the top).
func line(_ text: String, x: CGFloat, top: CGFloat, width: CGFloat? = nil, height: CGFloat = 0.04) -> RecognizedLine {
    RecognizedLine(
        text: text,
        box: CGRect(x: x, y: 1 - top - height, width: width ?? CGFloat(text.count) * 0.02, height: height)
    )
}

/// A tiny valid PNG, for engines that only check the image decodes.
func samplePNG() throws -> Data {
    try TextImageRenderer.png(lines: ["Hello"])
}
