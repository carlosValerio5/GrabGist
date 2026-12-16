import Foundation

/// Finds command-line tools such as `claude`. Apps opened from the Dock don't
/// get the user's shell PATH, so this also checks the usual install folders and,
/// as a last resort, asks a login shell.
public struct ExecutableLocator: Sendable {
    public var searchDirectories: [URL]
    public var pathVariable: String?
    public var useLoginShell: Bool
    private let runner: any ProcessRunning
    private let isExecutable: @Sendable (String) -> Bool

    public init(
        searchDirectories: [URL] = ExecutableLocator.defaultDirectories,
        pathVariable: String? = ProcessInfo.processInfo.environment["PATH"],
        useLoginShell: Bool = true,
        runner: any ProcessRunning = FoundationProcessRunner(),
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) {
        self.searchDirectories = searchDirectories
        self.pathVariable = pathVariable
        self.useLoginShell = useLoginShell
        self.runner = runner
        self.isExecutable = isExecutable
    }

    public static var defaultDirectories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appending(path: ".local/bin"),
            home.appending(path: ".claude/local"),
            home.appending(path: ".npm-global/bin"),
            home.appending(path: ".bun/bin"),
            URL(filePath: "/opt/homebrew/bin"),
            URL(filePath: "/usr/local/bin"),
            URL(filePath: "/usr/bin"),
        ]
    }

    /// - Parameter override: a path the user typed in settings; used when it is executable.
    public func locate(_ name: String, override: String? = nil) async -> URL? {
        if let override = override?.trimmingCharacters(in: .whitespaces), !override.isEmpty {
            let expanded = (override as NSString).expandingTildeInPath
            return isExecutable(expanded) ? URL(filePath: expanded) : nil
        }

        let pathDirectories = (pathVariable ?? "")
            .split(separator: ":")
            .map { URL(filePath: String($0)) }
        for directory in pathDirectories + searchDirectories {
            let candidate = directory.appending(path: name).path(percentEncoded: false)
            if isExecutable(candidate) { return URL(filePath: candidate) }
        }

        guard useLoginShell, name.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else {
            return nil
        }
        let output = try? await runner.run(
            URL(filePath: "/bin/zsh"),
            arguments: ["-lc", "command -v \(name)"],
            currentDirectory: nil,
            environment: nil,
            stdin: nil,
            timeout: .seconds(5)
        )
        guard let output, output.status == 0 else { return nil }
        let path = output.stdoutText
            .split(separator: "\n")
            .last
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return path.hasPrefix("/") && isExecutable(path) ? URL(filePath: path) : nil
    }
}
