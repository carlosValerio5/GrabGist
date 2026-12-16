import Foundation

public struct ClaudeCodeConfig: Codable, Sendable, Equatable {
    /// Path to the `claude` binary. Nil means find it automatically.
    public var executablePath: String?
    /// A Claude Code model alias ("sonnet", "haiku", "opus") or a full model ID.
    public var model: String
    public var timeoutSeconds: Int
    public var maxImageDimension: Int
    /// Load ~/.claude/settings.json (hooks, plugins). Off by default: they slow
    /// every capture down and some hooks block non-interactive runs.
    public var loadUserSettings: Bool

    public init(
        executablePath: String? = nil,
        model: String = "sonnet",
        timeoutSeconds: Int = 180,
        maxImageDimension: Int = 2000,
        loadUserSettings: Bool = false
    ) {
        self.executablePath = executablePath
        self.model = model
        self.timeoutSeconds = timeoutSeconds
        self.maxImageDimension = maxImageDimension
        self.loadUserSettings = loadUserSettings
    }

    public init(from decoder: any Decoder) throws {
        let defaults = ClaudeCodeConfig()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        executablePath = try c.decodeIfPresent(String.self, forKey: .executablePath)
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? defaults.model
        timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? defaults.timeoutSeconds
        maxImageDimension = try c.decodeIfPresent(Int.self, forKey: .maxImageDimension) ?? defaults.maxImageDimension
        loadUserSettings = try c.decodeIfPresent(Bool.self, forKey: .loadUserSettings) ?? defaults.loadUserSettings
    }
}

/// Engine: Claude Code in headless mode (`claude -p`), using the user's own
/// Claude subscription login. The screenshot leaves the Mac.
public struct ClaudeCodeEngine: TextExtractor {
    public let id = EngineID.claudeCode
    public static let imageFileName = "screenshot.png"

    private let config: ClaudeCodeConfig
    private let runner: any ProcessRunning
    private let locator: ExecutableLocator

    public init(
        config: ClaudeCodeConfig,
        runner: any ProcessRunning = FoundationProcessRunner(),
        locator: ExecutableLocator = ExecutableLocator()
    ) {
        self.config = config
        self.runner = runner
        self.locator = locator
    }

    public func availability() async -> EngineAvailability {
        guard let executable = await locator.locate("claude", override: config.executablePath) else {
            return .unavailable("The Claude Code CLI (`claude`) was not found. Install it, or set its path in Settings.")
        }
        guard let output = try? await runner.run(
            executable, arguments: ["auth", "status", "--json"],
            currentDirectory: nil, environment: nil, stdin: nil, timeout: .seconds(15)
        ) else {
            return .unavailable("`claude auth status` did not answer.")
        }
        struct Status: Decodable { let loggedIn: Bool }
        if let status = try? JSONDecoder().decode(Status.self, from: output.stdout), !status.loggedIn {
            return .unavailable("Claude Code is not signed in. Run `claude auth login` in Terminal.")
        }
        return .available
    }

    public func extract(_ request: ExtractionRequest) async throws -> EngineOutput {
        guard let executable = await locator.locate("claude", override: config.executablePath) else {
            throw GrabGistError.engineUnavailable(.claudeCode, "The `claude` command was not found.")
        }
        let image = try ImagePreprocessor.pngData(from: request.imageData, maxDimension: config.maxImageDimension)
        let workspace = try TemporaryWorkspace(prefix: "GrabGist-claude")
        defer { workspace.remove() }
        let imageURL = try workspace.write(image, named: Self.imageFileName)

        let output: ProcessOutput
        do {
            output = try await runner.run(
                executable,
                arguments: Self.arguments(prompt: Self.prompt(for: request, imagePath: imageURL.path(percentEncoded: false)),
                                          workspace: workspace.url, config: config),
                currentDirectory: workspace.url,
                environment: nil,
                stdin: nil,
                timeout: .seconds(config.timeoutSeconds)
            )
        } catch ProcessRunnerError.timedOut {
            throw GrabGistError.timedOut(.claudeCode, seconds: config.timeoutSeconds)
        }
        let text = OutputSanitizer.clean(try Self.parseResult(output), mode: request.mode)
        guard !text.isEmpty else { throw GrabGistError.noTextFound }
        return EngineOutput(text: text)
    }

    static func prompt(for request: ExtractionRequest, imagePath: String) -> String {
        """
        Use the Read tool to open the screenshot at \(imagePath), then follow these instructions. \
        Reply with the result only: no introduction, no explanation, no tool narration.

        \(Prompts.imageInstructions(for: request))
        """
    }

    /// The command line. Never `--bare`: it skips the keychain, so a
    /// subscription login would not be found.
    static func arguments(prompt: String, workspace: URL, config: ClaudeCodeConfig) -> [String] {
        var arguments = [
            "-p", prompt,
            "--output-format", "json",
            "--model", config.model,
            "--tools", "Read",
            "--allowedTools", "Read",
            "--add-dir", workspace.path(percentEncoded: false),
            "--no-session-persistence",
            "--strict-mcp-config",
            "--disable-slash-commands",
        ]
        if !config.loadUserSettings {
            arguments += ["--setting-sources", "project,local"]
        }
        return arguments
    }

    /// Reads the JSON that `claude -p --output-format json` prints.
    static func parseResult(_ output: ProcessOutput) throws -> String {
        struct Result: Decodable {
            let type: String?
            let subtype: String?
            let is_error: Bool?
            let result: String?
        }
        guard let result = try? JSONDecoder().decode(Result.self, from: output.stdout) else {
            let detail = [output.stderrText, output.stdoutText]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? "exit status \(output.status)"
            throw GrabGistError.engineFailed(.claudeCode, String(detail.prefix(500)))
        }
        if result.is_error == true || (result.subtype.map { $0 != "success" } ?? false) {
            let detail = result.result ?? result.subtype ?? "unknown error"
            throw GrabGistError.engineFailed(.claudeCode, String(detail.prefix(500)))
        }
        return result.result ?? ""
    }
}
