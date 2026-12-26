import Foundation

/// The recorder before it was renamed. Two recorders must never run at once, so `install` looks for the old login item.
/// Its name appears in this file only.
enum OldRecorder {
    static let label = "com.summitcodeworks.omnirec"
    static let programName = label.split(separator: ".").last.map(String.init) ?? label

    /// Shell commands that remove the old recorder: its own `uninstall` if the program is still there, otherwise the same by hand.
    /// Its recordings are kept either way.
    static func removalCommands(plist: String, plistExists: Bool, program: String?, service: String, isLoaded: Bool) -> [String] {
        if let program, FileManager.default.isExecutableFile(atPath: program) {
            return ["\(quoted(program)) uninstall && rm \(quoted(program))"]
        }
        return (isLoaded ? ["launchctl bootout \(service)"] : []) + (plistExists ? ["rm \(quoted(plist))"] : [])
    }

    private static func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
