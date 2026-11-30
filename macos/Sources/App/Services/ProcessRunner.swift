import Darwin
import Foundation

private final class ProcessRunState: @unchecked Sendable {
    private let lock = NSLock()
    private var outBuffer = Data()
    private var errBuffer = Data()
    private var resumed = false
    private let onOutput: @Sendable (String) -> Void

    init(onOutput: @escaping @Sendable (String) -> Void) {
        self.onOutput = onOutput
    }

    func appendStdout(_ data: Data) {
        let lines: [String] = lock.withLock {
            Self.consume(data: data, buffer: &outBuffer)
        }
        for line in lines {
            onOutput(line)
        }
    }

    func appendStderr(_ data: Data) {
        let lines: [String] = lock.withLock {
            Self.consume(data: data, buffer: &errBuffer)
        }
        for line in lines {
            onOutput(line)
        }
    }

    func flushRemaining() {
        let lines: [String] = lock.withLock {
            var result = [String]()
            if !outBuffer.isEmpty,
               let s = String(data: outBuffer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty {
                result.append(s)
            }
            if !errBuffer.isEmpty,
               let s = String(data: errBuffer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty {
                result.append(s)
            }
            outBuffer.removeAll()
            errBuffer.removeAll()
            return result
        }
        for line in lines {
            onOutput(line)
        }
    }

    func tryClaimResume() -> Bool {
        lock.withLock {
            if resumed {
                return false
            }
            resumed = true
            return true
        }
    }

    private static func consume(data: Data, buffer: inout Data) -> [String] {
        guard !data.isEmpty else { return [] }
        buffer.append(data)
        var lines = [String]()
        while let nlIndex = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[..<nlIndex]
            buffer.removeSubrange(...nlIndex)
            if let str = String(data: lineData, encoding: .utf8) {
                let clean = str.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if !clean.isEmpty {
                    lines.append(clean)
                }
            }
        }
        return lines
    }
}

public enum ProcessRunner {
    private static let extraSearchDirs = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
        "/opt/local/bin"
    ]

    public static func resolveToolPath(configuredPath: String, candidates: [String]) -> String? {
        let fm = FileManager.default

        let trimmed = configuredPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let expanded = NSString(string: trimmed).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return URL(fileURLWithPath: expanded).standardized.path
            }
            if let inPath = findExecutableInSearchDirs(named: expanded) {
                return inPath
            }
        }

        for candidate in candidates {
            let expanded = NSString(string: candidate).expandingTildeInPath
            if expanded.contains("/") {
                if fm.isExecutableFile(atPath: expanded) {
                    return URL(fileURLWithPath: expanded).standardized.path
                }
            } else if let found = findExecutableInSearchDirs(named: expanded) {
                return found
            }
        }

        return nil
    }

    private static func findExecutableInSearchDirs(named name: String) -> String? {
        guard !name.isEmpty else { return nil }
        let fm = FileManager.default
        if name.hasPrefix("/") {
            return fm.isExecutableFile(atPath: name) ? name : nil
        }

        var searchDirs = [String]()
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            searchDirs.append(contentsOf: pathEnv.split(separator: ":").map(String.init))
        }
        for dir in extraSearchDirs where !searchDirs.contains(dir) {
            searchDirs.append(dir)
        }

        for dir in searchDirs {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent(name).path
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func runAsync(
        executablePath: String,
        arguments: [String],
        workingDirectory: String,
        onOutput: @escaping @Sendable (String) -> Void
    ) async throws -> Int32 {
        try Task.checkCancellation()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)

        var env = ProcessInfo.processInfo.environment
        let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (["/opt/homebrew/bin", "/usr/local/bin"] + [currentPath]).joined(separator: ":")
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let state = ProcessRunState(onOutput: onOutput)

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            state.appendStdout(chunk)
        }

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            state.appendStderr(chunk)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { proc in
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    state.appendStdout(outPipe.fileHandleForReading.readDataToEndOfFile())
                    state.appendStderr(errPipe.fileHandleForReading.readDataToEndOfFile())
                    state.flushRemaining()

                    guard state.tryClaimResume() else { return }

                    if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        continuation.resume(returning: proc.terminationStatus)
                    }
                }

                do {
                    try process.run()
                } catch {
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    if state.tryClaimResume() {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            if process.isRunning {
                let pid = process.processIdentifier
                process.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                    if process.isRunning {
                        kill(pid, SIGKILL)
                    }
                }
            }
        }
    }
}
