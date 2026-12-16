import Foundation
import GrabGistCore

let usage = """
grabgist — pull text out of screenshots.

USAGE
  grabgist extract <image|-> [options]   Read an image file (or stdin) and print its text
  grabgist capture [options]             Select a screen region, print its text, copy it
  grabgist engines                       Show which engines are ready
  grabgist sample <out.png> <line>...    Render text lines into a PNG (for testing)

OPTIONS
  -m, --mode <raw|markdown|gist|translate>   Default: raw
  -e, --engine <vision|ollama|claude>        Default: the app's setting for the mode (Apple Vision)
  -l, --lang <language>                      Target language for translate. Default: English
  -p, --prompt <text>                        Extra instructions for AI engines
      --model <name>                         Model for the chosen AI engine
      --no-fallback                          Fail instead of falling back to Apple Vision
      --fast                                 Apple Vision's fast model (lower quality, no load time)
      --timings                              Print time per step to stderr
  -v, --verbose                              Print engine, timing and notes to stderr
"""

struct Options {
    var command = ""
    var positionals: [String] = []
    var mode = ExtractionMode.raw
    var engine: EngineID?
    var language: String?
    var prompt: String?
    var model: String?
    var fallback = true
    var verbose = false
    var timings = false
    var fast = false
}

enum CLIError: Error, CustomStringConvertible {
    case usage(String)
    var description: String {
        switch self { case .usage(let message): message }
    }
}

func parse(_ arguments: [String]) throws -> Options {
    var options = Options()
    var iterator = arguments.makeIterator()
    func value(for flag: String) throws -> String {
        guard let value = iterator.next() else { throw CLIError.usage("\(flag) needs a value.") }
        return value
    }
    while let argument = iterator.next() {
        switch argument {
        case "-m", "--mode":
            let raw = try value(for: argument)
            guard let mode = ExtractionMode(rawValue: raw) else { throw CLIError.usage("Unknown mode '\(raw)'.") }
            options.mode = mode
        case "-e", "--engine":
            let raw = try value(for: argument)
            guard let engine = EngineID(rawValue: raw) else { throw CLIError.usage("Unknown engine '\(raw)'.") }
            options.engine = engine
        case "-l", "--lang": options.language = try value(for: argument)
        case "-p", "--prompt": options.prompt = try value(for: argument)
        case "--model": options.model = try value(for: argument)
        case "--no-fallback": options.fallback = false
        case "-v", "--verbose": options.verbose = true
        case "--timings": options.timings = true
        case "--fast": options.fast = true
        case "-h", "--help": options.command = "help"
        default:
            if options.command.isEmpty { options.command = argument } else { options.positionals.append(argument) }
        }
    }
    return options
}

/// Settings saved by GrabGist.app, so the CLI behaves like the app.
func loadSettings() -> EngineSettings {
    SettingsStore.load()
}

func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func runExtraction(_ imageData: Data, options: Options) async throws {
    var settings = loadSettings()
    let engine = options.engine ?? settings.engine(for: options.mode)
    if let model = options.model {
        switch engine {
        case .ollama: settings.ollama.visionModel = model
        case .claudeCode: settings.claude.model = model
        case .appleVision: settings.ollama.textModel = model
        }
    }
    let request = ExtractionRequest(
        imageData: imageData,
        mode: options.mode,
        targetLanguage: options.language ?? settings.targetLanguage,
        customInstructions: options.prompt
    )
    let service: ExtractionService
    if options.fast {
        let vision = AppleVisionEngine(recognizer: settings.visionRecognizer(level: .fast))
        service = ExtractionService(engines: [vision])
    } else {
        service = ExtractionService.live(settings: settings)
    }
    let result = try await service.extract(request, using: engine, fallbackToVision: options.fallback && settings.fallbackToVision)
    print(result.text)
    if options.verbose {
        printError("[\(result.engine.displayName) · \(result.mode.displayName) · \(format(result.duration))]")
    }
    if options.timings {
        let steps = result.timings.map { "\($0.step) \(format($0.duration))" }
        printError("timings: " + (steps + ["total \(format(result.duration))"]).joined(separator: " · "))
    }
    for note in result.notes where options.verbose || result.engine != engine {
        printError("note: \(note)")
    }
}

func main() async -> Int32 {
    do {
        let options = try parse(Array(CommandLine.arguments.dropFirst()))
        switch options.command {
        case "extract":
            guard let path = options.positionals.first else { throw CLIError.usage("extract needs an image path, or - for stdin.") }
            let data = path == "-"
                ? FileHandle.standardInput.readDataToEndOfFile()
                : try Data(contentsOf: URL(filePath: (path as NSString).expandingTildeInPath))
            try await runExtraction(data, options: options)

        case "capture":
            let workspace = try TemporaryWorkspace()
            defer { workspace.remove() }
            let file = workspace.url.appending(path: "capture.png")
            let output = try await FoundationProcessRunner().run(
                URL(filePath: "/usr/sbin/screencapture"),
                arguments: ["-i", "-x", file.path(percentEncoded: false)],
                currentDirectory: nil, environment: nil, stdin: nil, timeout: .seconds(300)
            )
            guard output.status == 0, let data = try? Data(contentsOf: file) else {
                printError("Capture cancelled.")
                return 1
            }
            try await runExtraction(data, options: options)

        case "engines":
            let settings = loadSettings()
            let service = ExtractionService.live(settings: settings)
            for engine in EngineID.allCases {
                let availability = await service.availability(of: engine)
                let where_ = engine.isLocal ? "local" : "cloud"
                let state = availability.reason.map { "unavailable — \($0)" } ?? "ready"
                print("\(engine.rawValue.padding(toLength: 8, withPad: " ", startingAt: 0)) \(engine.displayName) (\(where_)): \(state)")
            }
            print("\nDefaults per mode:")
            for mode in ExtractionMode.allCases {
                print("  \(mode.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0)) → \(settings.engine(for: mode).displayName)")
            }

        case "sample":
            guard options.positionals.count >= 2 else { throw CLIError.usage("sample needs an output path and at least one line.") }
            let png = try TextImageRenderer.png(lines: Array(options.positionals.dropFirst()))
            try png.write(to: URL(filePath: options.positionals[0]))

        case "help", "":
            print(usage)

        default:
            throw CLIError.usage("Unknown command '\(options.command)'.\n\n\(usage)")
        }
        return 0
    } catch let error as CLIError {
        printError(error.description)
        return 64
    } catch {
        printError("error: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
        return 1
    }
}

exit(await main())

func format(_ duration: Duration) -> String {
    let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    return seconds < 1 ? String(format: "%.0fms", seconds * 1000) : String(format: "%.2fs", seconds)
}
