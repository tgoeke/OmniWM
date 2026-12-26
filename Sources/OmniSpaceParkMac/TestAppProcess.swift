import AppKit
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Synchronization
import TestAppCore

/// A test application, started as a child of this program and not through macOS. That is how it
/// notices when this program ends.
final class TestAppProcess: Sendable {
    private let process = Process()
    private let bytes = Mutex<[UInt8]>([])

    init(_ program: URL, _ arguments: [String], settings: Settings) throws {
        let pipe = Pipe()
        process.executableURL = program
        process.arguments = arguments
        process.environment = settings.environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] file in
            let data = file.availableData
            if data.isEmpty { file.readabilityHandler = nil } else { self?.bytes.withLock { $0 += data } }
        }
        do { try process.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            throw error
        }
    }

    var status: TestAppStatus {
        // Asked first. Once the program has ended, its last lines can still be on their way.
        let isRunning = process.isRunning
        let output = bytes.withLock { String(decoding: $0, as: UTF8.self) }
        let isNormal = !isRunning && process.terminationReason == .exit && process.terminationStatus == 0
        return TestAppStatus(
            pid: process.processIdentifier, output: output, end: isRunning ? nil : isNormal ? .normal : .other)
    }

    func quit() { NSRunningApplication(processIdentifier: process.processIdentifier)?.terminate() }

    func kill() {
        if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
    }

    /// In `.build/test-apps`, where `make apps` puts them. Nil if it was not built, or if this
    /// program is not inside a `.build` folder.
    static func program(_ kind: TestAppKind, for command: URL? = Bundle.main.executableURL) -> URL? {
        guard var folder = command?.resolvingSymlinksInPath() else { return nil }
        while folder.lastPathComponent != ".build" {
            guard folder.path != "/" else { return nil }
            folder.deleteLastPathComponent()
        }
        let program = folder.appending(
            path: "test-apps/\(kind.name).app/Contents/MacOS/omnipark-test-\(kind.rawValue)")
        return access(program.path, X_OK) == 0 ? program : nil
    }
}
