import Foundation

/// Output captured from a subprocess execution.
public struct ProcessOutput: Sendable, Hashable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let commandLine: String

    public var succeeded: Bool { exitCode == 0 }
}

/// Thread-safe accumulator used to collect Pipe chunks and emit streaming `LogLine`s under Swift 6.
private final class PipeLineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var collected = Data()
    private var lineBuffer = Data()
    private let level: LogLine.Level
    private let handler: LogHandler?

    init(level: LogLine.Level, handler: LogHandler?) {
        self.level = level
        self.handler = handler
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        var linesToEmit: [String] = []
        lock.lock()
        collected.append(data)
        if handler != nil {
            lineBuffer.append(data)
            while let nlIndex = lineBuffer.firstIndex(of: 0x0A) {
                let slice = lineBuffer[..<nlIndex]
                if let str = String(data: slice, encoding: .utf8) {
                    linesToEmit.append(str.trimmingCharacters(in: .newlines))
                }
                lineBuffer.removeSubrange(...nlIndex)
            }
        }
        lock.unlock()

        if let handler {
            for line in linesToEmit where !line.isEmpty {
                handler(LogLine(level: level, message: line))
            }
        }
    }

    func finish() -> String {
        var remainderLine: String?
        let result: String
        lock.lock()
        if handler != nil, !lineBuffer.isEmpty,
           let str = String(data: lineBuffer, encoding: .utf8) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                remainderLine = trimmed
            }
            lineBuffer.removeAll()
        }
        result = String(decoding: collected, as: UTF8.self)
        lock.unlock()

        if let handler, let remainderLine {
            handler(LogLine(level: level, message: remainderLine))
        }
        return result
    }
}

/// Executes external macOS tools (`clang`, `codesign`, `ditto`, `cp`, `open`, etc.)
/// with optional real-time streaming log callbacks.
public struct ProcessRunner: Sendable {
    public init() {}

    @discardableResult
    public func run(
        executable: String,
        arguments: [String],
        currentDirectory: URL? = nil,
        environment: [String: String]? = nil,
        streamOutput: Bool = true,
        log: LogHandler? = nil
    ) throws -> ProcessOutput {
        let cmdLine = ([executable] + arguments).joined(separator: " ")
        if streamOutput {
            log?(LogLine(level: .command, message: "$ \(cmdLine)"))
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectory {
            process.currentDirectoryURL = currentDirectory
        }
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (k, v) in environment {
                merged[k] = v
            }
            process.environment = merged
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        defer {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            try? stdoutPipe.fileHandleForReading.close()
            try? stderrPipe.fileHandleForReading.close()
        }

        let outCollector = PipeLineCollector(level: .info, handler: streamOutput ? log : nil)
        let errCollector = PipeLineCollector(level: .warning, handler: streamOutput ? log : nil)

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                outCollector.append(chunk)
            }
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                errCollector.append(chunk)
            }
        }

        try process.run()
        // Close parent's copies of write ends immediately so EOF is observed cleanly.
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()
        process.waitUntilExit()

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        let outTail = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        if !outTail.isEmpty { outCollector.append(outTail) }
        let errTail = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        if !errTail.isEmpty { errCollector.append(errTail) }

        let stdoutStr = outCollector.finish()
        let stderrStr = errCollector.finish()

        return ProcessOutput(
            exitCode: process.terminationStatus,
            stdout: stdoutStr,
            stderr: stderrStr,
            commandLine: cmdLine
        )
    }

    /// Execute and throw `R1999Error.commandFailed` if exit status != 0.
    @discardableResult
    public func runChecked(
        executable: String,
        arguments: [String],
        currentDirectory: URL? = nil,
        environment: [String: String]? = nil,
        streamOutput: Bool = true,
        log: LogHandler? = nil
    ) throws -> ProcessOutput {
        let output = try run(
            executable: executable,
            arguments: arguments,
            currentDirectory: currentDirectory,
            environment: environment,
            streamOutput: streamOutput,
            log: log
        )
        guard output.succeeded else {
            throw R1999Error.commandFailed(
                command: output.commandLine,
                exitCode: output.exitCode,
                stderr: output.stderr.isEmpty ? output.stdout : output.stderr
            )
        }
        return output
    }
}
