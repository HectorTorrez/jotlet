import Foundation

struct CLIInvocation: Sendable {
    let executablePath: String
    let arguments: [String]
    let stdin: String
    let workingDirectory: URL
    let environment: [String: String]
    let outputFileURL: URL?

    init(
        executablePath: String,
        arguments: [String],
        stdin: String = "",
        workingDirectory: URL = FileManager.default.temporaryDirectory,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        outputFileURL: URL? = nil
    ) {
        self.executablePath = executablePath
        self.arguments = arguments
        self.stdin = stdin
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.outputFileURL = outputFileURL
    }
}

struct CLIProcessResult: Sendable, Equatable {
    let stdout: String
    let stderr: String
    let exitCode: Int32
    let outputFileText: String?

    /// Prefers the dedicated output file (e.g. Codex `-o`) when present and non-empty.
    var preferredOutput: String {
        if let outputFileText, !outputFileText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return outputFileText
        }
        return stdout
    }
}

enum CLIProcessError: LocalizedError, Equatable, Sendable {
    case launchFailed(String)
    case nonZeroExit(code: Int32, stderr: String)
    case cancelled
    case timedOut
    case emptyOutput

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message):
            String(localized: "Couldn’t start CLI process: \(message)")
        case .nonZeroExit(let code, let stderr):
            stderr.isEmpty
                ? String(localized: "CLI exited with status \(code).")
                : stderr
        case .cancelled:
            String(localized: "Request cancelled.")
        case .timedOut:
            String(localized: "The request timed out.")
        case .emptyOutput:
            String(localized: "The AI tool returned an empty response.")
        }
    }
}

protocol CLIProcessRunning: Sendable {
    func run(_ invocation: CLIInvocation, timeout: Duration) async throws -> CLIProcessResult
    func run(
        _ invocation: CLIInvocation,
        timeout: Duration,
        onStdoutChunk: (@Sendable (String) -> Void)?
    ) async throws -> CLIProcessResult
}

extension CLIProcessRunning {
    func run(
        _ invocation: CLIInvocation,
        timeout: Duration,
        onStdoutChunk: (@Sendable (String) -> Void)?
    ) async throws -> CLIProcessResult {
        try await run(invocation, timeout: timeout)
    }
}

struct CLIProcessRunner: CLIProcessRunning {
    private static let maxOutputBytes = 5 * 1024 * 1024

    func run(_ invocation: CLIInvocation, timeout: Duration = .seconds(180)) async throws -> CLIProcessResult {
        try await run(invocation, timeout: timeout, onStdoutChunk: nil)
    }

    func run(
        _ invocation: CLIInvocation,
        timeout: Duration = .seconds(180),
        onStdoutChunk: (@Sendable (String) -> Void)?
    ) async throws -> CLIProcessResult {
        let fm = FileManager.default
        try fm.createDirectory(
            at: invocation.workingDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: invocation.workingDirectory.path)
        Self.pruneStaleTempFiles(in: invocation.workingDirectory)

        defer {
            if let outputFileURL = invocation.outputFileURL {
                try? fm.removeItem(at: outputFileURL)
            }
        }

        let box = ProcessBox()

        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: CLIProcessResult.self) { group in
                group.addTask {
                    try await self.execute(invocation, box: box, onStdoutChunk: onStdoutChunk)
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    box.terminate()
                    throw CLIProcessError.timedOut
                }

                guard let result = try await group.next() else {
                    throw CLIProcessError.cancelled
                }
                group.cancelAll()
                return result
            }
        } onCancel: {
            box.terminate()
        }
    }

    private static func pruneStaleTempFiles(in directory: URL) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for name in entries where name.hasPrefix("jotlet-codex-") && name.hasSuffix(".md") {
            let fileURL = directory.appendingPathComponent(name)
            if let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]),
               let modified = values.contentModificationDate,
               modified < cutoff {
                try? fm.removeItem(at: fileURL)
            }
        }
    }

    private func execute(
        _ invocation: CLIInvocation,
        box: ProcessBox,
        onStdoutChunk: (@Sendable (String) -> Void)?
    ) async throws -> CLIProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: invocation.executablePath)
            process.arguments = invocation.arguments
            process.currentDirectoryURL = invocation.workingDirectory
            process.environment = invocation.environment

            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let stdoutBuffer = DataBuffer(limit: Self.maxOutputBytes)
            let stderrBuffer = DataBuffer(limit: Self.maxOutputBytes)
            let readGroup = DispatchGroup()

            readGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let handle = stdoutPipe.fileHandleForReading
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    stdoutBuffer.append(chunk)
                    if let onStdoutChunk, let text = String(data: chunk, encoding: .utf8), !text.isEmpty {
                        onStdoutChunk(text)
                    }
                }
                readGroup.leave()
            }

            readGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let handle = stderrPipe.fileHandleForReading
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    stderrBuffer.append(chunk)
                }
                readGroup.leave()
            }

            process.terminationHandler = { terminated in
                readGroup.wait()

                if box.wasTerminated {
                    continuation.resume(throwing: CLIProcessError.cancelled)
                    return
                }

                let stdout = String(data: stdoutBuffer.get(), encoding: .utf8) ?? ""
                let stderr = String(data: stderrBuffer.get(), encoding: .utf8) ?? ""
                let outputFileText = invocation.outputFileURL.flatMap {
                    try? String(contentsOf: $0, encoding: .utf8)
                }

                let result = CLIProcessResult(
                    stdout: stdout,
                    stderr: stderr,
                    exitCode: terminated.terminationStatus,
                    outputFileText: outputFileText
                )

                if terminated.terminationStatus != 0 {
                    let trimmedErr = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    let trimmedOut = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    let message = trimmedErr.isEmpty ? trimmedOut : trimmedErr
                    continuation.resume(
                        throwing: CLIProcessError.nonZeroExit(
                            code: terminated.terminationStatus,
                            stderr: message
                        )
                    )
                    return
                }

                continuation.resume(returning: result)
            }

            guard box.install(process) else {
                continuation.resume(throwing: CLIProcessError.cancelled)
                return
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: CLIProcessError.launchFailed(error.localizedDescription))
                return
            }

            let inputData = Data(invocation.stdin.utf8)
            DispatchQueue.global(qos: .userInitiated).async {
                if !inputData.isEmpty {
                    try? stdinPipe.fileHandleForWriting.write(contentsOf: inputData)
                }
                try? stdinPipe.fileHandleForWriting.close()
            }
        }
    }
}

private final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var terminated = false

    var wasTerminated: Bool {
        lock.withLock { terminated }
    }

    func install(_ process: Process) -> Bool {
        lock.withLock {
            guard !terminated else { return false }
            self.process = process
            return true
        }
    }

    func terminate() {
        let target: Process? = lock.withLock {
            terminated = true
            return process
        }
        if let target, target.isRunning {
            let pid = target.processIdentifier
            target.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                if target.isRunning, pid > 0 {
                    kill(pid, SIGKILL)
                }
            }
        }
    }
}

private final class DataBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var data = Data()

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ chunk: Data) {
        lock.withLock {
            let remaining = limit - data.count
            guard remaining > 0 else { return }
            if chunk.count <= remaining {
                data.append(chunk)
            } else {
                data.append(chunk.prefix(remaining))
            }
        }
    }

    func get() -> Data {
        lock.withLock { data }
    }
}
