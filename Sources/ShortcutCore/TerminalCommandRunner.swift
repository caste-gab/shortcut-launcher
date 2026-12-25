import Darwin
import Dispatch
import Foundation

public struct TerminalCommandResult: Equatable, Sendable {
    public let standardOutput: String
    public let standardError: String
    public let exitCode: Int32
    public let outputWasTruncated: Bool
    public let wasInterrupted: Bool
    /// The folder the command ended in, where the next command of the session starts.
    public let workingDirectory: String
}

/// Stops one running command. Safe to call from any thread, before, during, or after the run.
public final class TerminalCommandInterruption: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var requestedGracePeriod: TimeInterval?

    public init() {}

    public var wasRequested: Bool {
        lock.withLock { requestedGracePeriod != nil }
    }

    /// Asks the command and the processes it started to end, then forces them if the command is still running.
    public func interrupt(forceAfter gracePeriod: TimeInterval = 5) {
        lock.withLock {
            guard requestedGracePeriod == nil else { return }
            requestedGracePeriod = gracePeriod
            terminate(forceAfter: gracePeriod)
        }
    }

    fileprivate func attach(_ process: Process) {
        lock.withLock {
            self.process = process
            if let requestedGracePeriod { terminate(forceAfter: requestedGracePeriod) }
        }
    }

    /// Returns whether the interruption arrived while the command was still running.
    fileprivate func detach() -> Bool {
        lock.withLock {
            process = nil
            return requestedGracePeriod != nil
        }
    }

    private func terminate(forceAfter gracePeriod: TimeInterval) {
        guard process != nil else { return }
        send(SIGTERM)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + gracePeriod) { [self] in
            lock.withLock { send(SIGKILL) }
        }
    }

    private func send(_ signal: Int32) {
        guard let process, process.isRunning else { return }
        let processID = process.processIdentifier
        // Foundation starts each Process in its own group; never signal the app's group if that changes.
        let ownsGroup = getpgid(processID) == processID
        kill(ownsGroup ? -processID : processID, signal)
    }
}

public struct TerminalCommandRunner: Sendable {
    public init() {}

    public func run(
        _ command: String,
        in workingDirectory: String? = nil,
        interruption: TerminalCommandInterruption? = nil
    ) throws -> TerminalCommandResult {
        guard !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ShortcutError.invalidAction
        }

        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let outputCapture = TerminalPipeCapture(handle: outputPipe.fileHandleForReading)
        let errorCapture = TerminalPipeCapture(handle: errorPipe.fileHandleForReading)
        try outputCapture.prepareForNonblockingRead()
        try errorCapture.prepareForNonblockingRead()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        let startingFolder = Self.existingFolder(workingDirectory)
        let folderReport = FileManager.default.temporaryDirectory
            .appendingPathComponent("shortcut-terminal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folderReport) }
        // On exit the shell writes its folder to a file: stdout belongs to the command and may be truncated.
        // If the app has quit meanwhile, nobody would read or remove that file, so it is not written.
        let reportFolder = "kill -0 $PPID 2>/dev/null && print -rn -- \"$PWD\" >| \(Self.shellQuoted(folderReport.path))"
        process.arguments = ["-lc", "trap \(Self.shellQuoted(reportFolder)) EXIT; \(command)"]
        process.currentDirectoryURL = startingFolder
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let outputQueue = DispatchQueue(label: "ShortcutCore.TerminalCommandRunner.stdout", qos: .utility)
        let errorQueue = DispatchQueue(label: "ShortcutCore.TerminalCommandRunner.stderr", qos: .utility)
        let readers = DispatchGroup()
        let outputSource = DispatchSource.makeReadSource(
            fileDescriptor: outputCapture.fileDescriptor,
            queue: outputQueue
        )
        let errorSource = DispatchSource.makeReadSource(
            fileDescriptor: errorCapture.fileDescriptor,
            queue: errorQueue
        )
        readers.enter()
        outputSource.setEventHandler { [weak outputSource] in
            if outputCapture.drainAvailable() {
                outputSource?.cancel()
            }
        }
        readers.enter()
        errorSource.setEventHandler { [weak errorSource] in
            if errorCapture.drainAvailable() {
                errorSource?.cancel()
            }
        }
        outputSource.setCancelHandler {
            outputCapture.close()
            readers.leave()
        }
        errorSource.setCancelHandler {
            errorCapture.close()
            readers.leave()
        }
        outputSource.resume()
        errorSource.resume()

        do {
            try process.run()
        } catch {
            outputSource.cancel()
            errorSource.cancel()
            readers.wait()
            try? outputPipe.fileHandleForWriting.close()
            try? errorPipe.fileHandleForWriting.close()
            throw error
        }
        try? outputPipe.fileHandleForWriting.close()
        try? errorPipe.fileHandleForWriting.close()

        interruption?.attach(process)
        process.waitUntilExit()
        let wasInterrupted = interruption?.detach() ?? false
        outputQueue.sync {
            _ = outputCapture.drainAvailable()
            outputSource.cancel()
        }
        errorQueue.sync {
            _ = errorCapture.drainAvailable()
            errorSource.cancel()
        }
        readers.wait()
        return TerminalCommandResult(
            standardOutput: outputCapture.text,
            standardError: errorCapture.text,
            exitCode: process.terminationStatus,
            outputWasTruncated: outputCapture.wasTruncated || errorCapture.wasTruncated,
            wasInterrupted: wasInterrupted,
            workingDirectory: (try? String(contentsOf: folderReport, encoding: .utf8)) ?? startingFolder.path
        )
    }

    private static func existingFolder(_ path: String?) -> URL {
        var isFolder: ObjCBool = false
        guard let path,
              FileManager.default.fileExists(atPath: path, isDirectory: &isFolder),
              isFolder.boolValue else {
            return FileManager.default.homeDirectoryForCurrentUser
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

private final class TerminalPipeCapture: @unchecked Sendable {
    // shortcut: cap each stream at 1 MiB; raise if real commands need more captured output.
    private static let maximumBytes = 1_048_576

    private let handle: FileHandle
    let fileDescriptor: Int32
    private let lock = NSLock()
    private var data = Data()
    private var truncated = false
    private var isClosed = false

    init(handle: FileHandle) {
        self.handle = handle
        fileDescriptor = handle.fileDescriptor
    }

    func prepareForNonblockingRead() throws {
        let flags = fcntl(handle.fileDescriptor, F_GETFL)
        guard flags != -1,
              fcntl(handle.fileDescriptor, F_SETFL, flags | O_NONBLOCK) != -1 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }

    var wasTruncated: Bool {
        lock.lock()
        defer { lock.unlock() }
        return truncated
    }

    func drainAvailable() -> Bool {
        lock.lock()
        let isClosed = self.isClosed
        lock.unlock()
        guard !isClosed else { return true }

        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let bytesRead = buffer.withUnsafeMutableBufferPointer {
                Darwin.read(fileDescriptor, $0.baseAddress!, $0.count)
            }
            if bytesRead == 0 { return true }
            if bytesRead < 0 {
                if errno == EINTR { continue }
                return false
            }
            let byteCount = Int(bytesRead)

            lock.lock()
            let remaining = Self.maximumBytes - data.count
            if remaining > 0 {
                data.append(contentsOf: buffer.prefix(min(byteCount, remaining)))
            }
            if byteCount > remaining {
                truncated = true
            }
            lock.unlock()
        }
    }

    func close() {
        lock.lock()
        guard !isClosed else {
            lock.unlock()
            return
        }
        isClosed = true
        lock.unlock()
        try? handle.close()
    }
}
