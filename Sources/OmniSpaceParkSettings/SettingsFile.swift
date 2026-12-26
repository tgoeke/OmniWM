import Foundation
import Synchronization

/// The optional file with the changed settings. It is only read, never written, and no other
/// file in its folder is touched, because the folder is shared.
public struct SettingsFile: Sendable {
    private struct Unreadable: Error { let reason: String }

    public static var standardPath: String { Folders.settingsFile }

    public let path: String
    /// All of the defaults if the file has any mistake.
    public let settings: Settings
    /// Nil if the file has no mistake or does not exist. No line is indented as the results of
    /// `gather-windows` are.
    public let problem: String?
    private let exists: Bool

    public init(path: String = SettingsFile.standardPath) {
        self.path = path
        var settings = Settings()
        var mistakes: [String] = []
        var exists = true
        do {
            if let json = try Self.readInTime(path) { settings = try Settings(json: json) } else { exists = false }
        } catch let error as Settings.Mistakes {
            mistakes = error.lines
        } catch {
            mistakes = [(error as? Unreadable)?.reason ?? "the file could not be read"]
        }
        self.settings = settings
        self.exists = exists
        problem = mistakes.isEmpty
            ? nil : (["Mistakes in the settings file \(path):"] + mistakes.map { "- \($0)" }).joined(separator: "\n")
    }

    /// The settings of the tool that started this program, without looking at the file. Those of the file if
    /// the program was started in another way.
    public static func fromStarter(
        environment: [String: String] = ProcessInfo.processInfo.environment, path: String = standardPath
    ) -> SettingsFile {
        guard let text = environment[Settings.environmentName], let settings = try? Settings(json: Data(text.utf8))
        else { return SettingsFile(path: path) }
        return SettingsFile(path: path, settings: settings)
    }

    private init(path: String, settings: Settings) {
        (self.path, self.settings, problem, exists) = (path, settings, nil, true)
    }

    /// For `parktest settings`.
    public var list: [String] {
        let state = problem != nil ? "It is not used, because of the mistakes above. These are the defaults."
            : exists ? "Changed settings are marked with *." : "It does not exist, so every setting has its default."
        var lines = (problem.map { [$0] } ?? []) + ["Settings file: \(path)", state]
        for setting in Setting.allCases {
            let isChanged = settings.isChanged(setting)
            lines.append(
                "\(isChanged ? "*" : " ") \(setting.rawValue): \(settings.text(setting)) "
                    + "(\(isChanged ? "changed, " : "")default \(setting.standardText), accepts \(setting.rangeText))")
            lines.append("      \(setting.definition.purpose)")
        }
        return lines
    }

    // MARK: Reading

    /// Opening a file can take forever, for example if it is a link to a server that is gone. That must
    /// not hold up a rescue. The limit is a default, because the file that could change it is not read yet.
    private static func readInTime(_ path: String) throws -> Data? {
        final class Answer: Sendable { let value = Mutex<Result<Data?, Unreadable>?>(nil) }
        let answer = Answer()
        let isDone = DispatchSemaphore(value: 0)
        let thread = Thread {
            let result = Result { () throws(Unreadable) in try read(path) }
            answer.value.withLock { $0 = result }
            isDone.signal()
        }
        thread.qualityOfService = .userInitiated
        thread.start()
        _ = isDone.wait(timeout: .now() + Settings().time(.rescueRequest).inSeconds)
        guard let result = answer.value.withLock({ $0 }) else {
            throw Unreadable(reason: "the file could not be read in time")
        }
        return try result.get()
    }

    /// Nil if there is no file.
    private static func read(_ path: String) throws(Unreadable) -> Data? {
        // O_NONBLOCK, because opening a pipe would wait for somebody to write to it.
        let file = open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC)
        guard file >= 0 else {
            let reason = errno
            var about = stat()
            // A link to nothing is a mistake, not a missing file.
            if reason == ENOENT, lstat(path, &about) != 0 {
                guard Folders.isBehindBrokenLink(path) else { return nil }
                throw Unreadable(reason: "a link to its folder leads to nothing")
            }
            throw Unreadable(reason: "the file could not be opened: \(String(cString: strerror(reason)))")
        }
        defer { close(file) }
        var about = stat()
        guard fstat(file, &about) == 0, about.st_mode & S_IFMT == S_IFREG else {
            throw Unreadable(reason: "it must be an ordinary file")
        }
        let mostBytes = 100_000
        var bytes = [UInt8](repeating: 0, count: mostBytes + 1)
        var count = 0
        while count < bytes.count {
            let more = bytes.withUnsafeMutableBytes { Darwin.read(file, $0.baseAddress! + count, $0.count - count) }
            if more < 0, errno == EINTR { continue }
            guard more >= 0 else {
                throw Unreadable(reason: "the file could not be read: \(String(cString: strerror(errno)))")
            }
            if more == 0 { return Data(bytes.prefix(count)) }
            count += more
        }
        throw Unreadable(reason: "the file must not be larger than \(mostBytes) bytes")
    }
}
