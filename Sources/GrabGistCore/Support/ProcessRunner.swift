import Foundation

public struct ProcessOutput: Sendable, Equatable {
    public var status: Int32
    public var stdout: Data
    public var stderr: Data

    public init(status: Int32, stdout: Data, stderr: Data = Data()) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }

    public var stdoutText: String { String(decoding: stdout, as: UTF8.self) }
    public var stderrText: String { String(decoding: stderr, as: UTF8.self) }
}

public enum ProcessRunnerError: Error, Equatable {
    case timedOut(seconds: Int)
}

/// Runs a child process. A protocol so engines can be tested without spawning anything.
public protocol ProcessRunning: Sendable {
    func run(
        _ executable: URL,
        arguments: [String],
        currentDirectory: URL?,
        environment: [String: String]?,
        stdin: Data?,
        timeout: Duration
    ) async throws -> ProcessOutput
}

/// `Foundation.Process` with non-blocking output collection and a timeout.
public struct FoundationProcessRunner: ProcessRunning {
    public init() {}

    public func run(
        _ executable: URL,
        arguments: [String],
        currentDirectory: URL? = nil,
        environment: [String: String]? = nil,
        stdin: Data? = nil,
        timeout: Duration
    ) async throws -> ProcessOutput {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        if let environment { process.environment = environment }

        let out = OutputCollector()
        let err = OutputCollector()
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        out.attach(outPipe.fileHandleForReading)
        err.attach(errPipe.fileHandleForReading)

        let inPipe = stdin == nil ? nil : Pipe()
        process.standardInput = inPipe ?? FileHandle.nullDevice

        let (exits, exitContinuation) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { finished in
            exitContinuation.yield(finished.terminationStatus)
            exitContinuation.finish()
        }

        try process.run()
        let box = ProcessBox(process)

        if let stdin, let inPipe {
            let handle = inPipe.fileHandleForWriting
            try? handle.write(contentsOf: stdin)
            try? handle.close()
        }

        let watchdog = Task {
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { box.terminateForTimeout() }
        }

        let status = await withTaskCancellationHandler {
            var status: Int32 = -1
            for await code in exits { status = code }
            return status
        } onCancel: {
            box.terminate()
        }
        watchdog.cancel()

        // Output can arrive slightly after exit; wait briefly for EOF. Children
        // of the process may keep the pipe open, so don't wait forever.
        for _ in 0..<100 where !(out.isFinished && err.isFinished) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        out.detach()
        err.detach()

        try Task.checkCancellation()
        if box.didTimeOut {
            throw ProcessRunnerError.timedOut(seconds: Int(timeout.components.seconds))
        }
        return ProcessOutput(status: status, stdout: out.data, stderr: err.data)
    }
}

/// Collects a pipe's output from its readability handler.
private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var finished = false
    private var handle: FileHandle?

    var data: Data { lock.withLock { buffer } }
    var isFinished: Bool { lock.withLock { finished } }

    func attach(_ handle: FileHandle) {
        self.handle = handle
        handle.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard let self else { return }
            self.lock.withLock {
                if chunk.isEmpty {
                    self.finished = true
                    handle.readabilityHandler = nil
                } else {
                    self.buffer.append(chunk)
                }
            }
        }
    }

    func detach() {
        handle?.readabilityHandler = nil
    }
}

/// `Process` is not Sendable; this box confines access behind a lock.
private final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var timedOut = false

    init(_ process: Process) { self.process = process }

    var didTimeOut: Bool { lock.withLock { timedOut } }

    func terminateForTimeout() {
        lock.withLock {
            guard process.isRunning else { return }
            timedOut = true
            process.terminate()
        }
    }

    func terminate() {
        lock.withLock {
            if process.isRunning { process.terminate() }
        }
    }
}
