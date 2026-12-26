import AppKit
import Foundation

public struct OmniSpaceLocation: Equatable, Sendable {
    public var cliPath: String
    public var bundleId: String?
    public var pid: Int32?
    /// The CLI is the one inside the app. It needs `OMNIWM_SOCKET` to find an app that was started with it, and never opens the
    /// original OmniWM's socket, because it adds its own ending to the path. Another program may not, so it gets no path.
    public var isBundled: Bool
    public init(cliPath: String, bundleId: String? = nil, pid: Int32? = nil, isBundled: Bool = false) {
        (self.cliPath, self.bundleId, self.pid, self.isBundled) = (cliPath, bundleId, pid, isBundled)
    }
}

public protocol OmniSpaceLocating: Sendable {
    /// Called before every use, because the app can be replaced or restarted at any time.
    func locate() -> OmniSpaceLocation?
}

/// Uses the `osctl` inside the running app, whose protocol version matches that app.
public struct RunningAppLocator: OmniSpaceLocating {
    /// The only app that is recorded. The original OmniWM has other identifiers and is never contacted.
    public static let bundleId = "works.summitcode.omnispacewm"
    /// The release and the developer build of the original OmniWM. Their own windows are never recorded.
    static let originalBundleIds: Set = ["com.barut.OmniWM", "com.barut.OmniWM.dev"]

    struct RunningApp {
        var url: URL?
        var pid: Int32
    }
    private let override: String?
    /// `OSREC_OSCTL` leads to the command of the original OmniWM, which must never be asked. Nothing is located then.
    public let overridesWithOriginal: Bool
    private let runningApps: @Sendable (String) -> [RunningApp]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.init(environment: environment) { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
                .map { RunningApp(url: $0.bundleURL, pid: $0.processIdentifier) }
        }
    }

    /// `runningApps` returns the running apps with a bundle ID; tests pass their own.
    init(environment: [String: String], runningApps: @escaping @Sendable (String) -> [RunningApp]) {
        override = environment["OSREC_OSCTL"].flatMap { $0.isEmpty ? nil : $0 }
        overridesWithOriginal = override.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().lastPathComponent.lowercased() == "omniwmctl" } ?? false
        self.runningApps = runningApps
    }

    public func locate() -> OmniSpaceLocation? {
        if overridesWithOriginal { return nil }
        for app in runningApps(Self.bundleId) {
            guard let path = override ?? app.url?.appendingPathComponent("Contents/MacOS/osctl").path else { continue }
            return OmniSpaceLocation(cliPath: path, bundleId: Self.bundleId, pid: app.pid, isBundled: override == nil)
        }
        return override.map { OmniSpaceLocation(cliPath: $0) }
    }
}

/// Fixed reason codes. These are what the journal and the terminal show, never text from OmniSpaceWM.
public enum OmniSpaceFailure: String, Error, Sendable {
    case notRunning = "app_not_running"
    case rejected
    case unauthorized
    case protocolMismatch = "protocol_mismatch"
    case transport = "transport_failure"
    case invalidArguments = "invalid_arguments"
    case internalError = "internal_error"
    case timedOut = "timed_out"
    case cancelled
    case unreadableOutput = "unreadable_output"
    case outputTooLarge = "output_too_large"
    case cannotStart = "cli_cannot_start"
    case crashed = "cli_crashed"
    case streamEnded = "stream_ended"

    /// The failure a finished child stands for, or nil if it exited with 0.
    static func from(_ end: ProcessEnd, code: String?) -> OmniSpaceFailure? {
        switch end {
        case .exited(0): nil
        case .exited(1):
            switch code {
            case "protocol_mismatch": .protocolMismatch
            case "unauthorized": .unauthorized
            default: .rejected
            }
        case .exited(2): .transport
        case .exited(3): .invalidArguments
        case .exited: .internalError
        case .signaled: .crashed
        case .timedOut: .timedOut
        case .cancelled: .cancelled
        case .outputTooLarge: .outputTooLarge
        case .failedToStart: .cannotStart
        }
    }
}

public struct OmniSpaceVersion: Equatable, Sendable {
    /// App version, plus "+commit" when OmniSpaceWM reports one.
    public var version: String?
    public var protocolVersion: Int?
    public init(version: String? = nil, protocolVersion: Int? = nil) { (self.version, self.protocolVersion) = (version, protocolVersion) }
}

public struct OmniSpaceClient: Sendable {
    static let windowsQuery = ["query", "windows", "--fields",
        "id,pid,window-id,workspace,display,app,frame,mode,layout-reason,is-visible,is-app-hidden,hidden-reason,column-index", "--format", "json"]
    static let displaysQuery = ["query", "displays", "--fields", "id,name,uuid,is-main,frame,visible-frame,orientation,active-workspace", "--format", "json"]
    static let workspacesQuery = ["query", "workspaces", "--fields", "id,raw-name,layout,display,is-visible", "--format", "json"]
    static let versionQuery = ["version", "--format", "json"]
    static let subscription = ["subscribe", "windows-changed,layout-changed,active-workspace,display-changed", "--format", "ndjson"]

    let runner: any ProcessRunning
    let timeoutMs: Int
    let cancel: Cancellation?

    public init(runner: any ProcessRunning = ChildProcessRunner(), timeoutMs: Int, cancel: Cancellation? = nil) {
        (self.runner, self.timeoutMs, self.cancel) = (runner, timeoutMs, cancel)
    }

    func windows(_ at: OmniSpaceLocation) -> Result<[WindowState], OmniSpaceFailure> {
        ask(at, Self.windowsQuery) { Decoding.windows($0, appPid: at.pid) }
    }
    func displays(_ at: OmniSpaceLocation) -> Result<[DisplayState], OmniSpaceFailure> { ask(at, Self.displaysQuery, Decoding.displays) }
    func workspaces(_ at: OmniSpaceLocation) -> Result<[WorkspaceState], OmniSpaceFailure> { ask(at, Self.workspacesQuery, Decoding.workspaces) }
    public func version(_ at: OmniSpaceLocation) -> Result<OmniSpaceVersion, OmniSpaceFailure> { ask(at, Self.versionQuery, Decoding.version) }

    private func ask<T>(_ at: OmniSpaceLocation, _ arguments: [String], _ decode: (Data) -> T?) -> Result<T, OmniSpaceFailure> {
        let outcome = runner.run(at.cliPath, arguments, passesSocket: at.isBundled, timeoutMs: timeoutMs, cancel: cancel)
        if let failure = OmniSpaceFailure.from(outcome.end, code: Decoding.header(outcome.output)?.code) { return .failure(failure) }
        return decode(outcome.output).map(Result.success) ?? .failure(.unreadableOutput)
    }
}
