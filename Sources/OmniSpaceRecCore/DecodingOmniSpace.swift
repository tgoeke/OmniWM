import Foundation

/// Decoders for `omniwmctl` JSON output.
///
/// Only the fields listed here are ever read. `title`, `app.name` and `displayName` are deliberately absent, because
/// they carry window titles or user text. Every remaining string is checked against a narrow character set, so free
/// text cannot arrive through a field that normally holds an identifier.
enum Decoding {
    /// An enum-like value such as `workspace-inactive`. Unknown values pass through; anything that is not a token becomes "unknown".
    static func token(_ value: String?) -> String? {
        guard let value else { return nil }
        let valid = (1...40).contains(value.utf8.count) && value.utf8.allSatisfy {
            (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D || $0 == 0x5F
        }
        return valid ? value : "unknown"
    }

    /// A bundle ID, UUID, display ID or version. Returns nil for anything with spaces or unusual characters.
    static func identifier(_ value: String?) -> String? {
        guard let value, (1...255).contains(value.utf8.count) else { return nil }
        let valid = value.utf8.allSatisfy {
            (0x61...0x7A).contains($0) || (0x41...0x5A).contains($0) || (0x30...0x39).contains($0) || ".-_:+".utf8.contains($0)
        }
        return valid ? value : nil
    }

    /// Reads the response header only. Used for errors and for every subscription line.
    static func header(_ data: Data) -> Header? { try? JSONDecoder().decode(Header.self, from: data) }

    static func windows(_ data: Data, omniwmPid: Int32?) -> [WindowState]? {
        guard let items = payload(WindowsPayload.self, data)?.windows else { return nil }
        var seen = Set<Int>()
        let result = items.compactMap { $0.value?.state(omniwmPid: omniwmPid) }.filter { seen.insert($0.windowId).inserted }
        return result.isEmpty && !items.isEmpty ? nil : result.sorted { $0.windowId < $1.windowId }
    }

    /// Fails as a whole if any display lacks an ID or a frame: judging windows against a partial display list would
    /// invent anomalies.
    static func displays(_ data: Data) -> [DisplayState]? {
        guard let items = payload(DisplaysPayload.self, data)?.displays, !items.isEmpty else { return nil }
        let result = items.compactMap { $0.value?.state }
        guard result.count == items.count, Set(result.map(\.id)).count == result.count else { return nil }
        return result.sorted { $0.id < $1.id }
    }

    static func workspaces(_ data: Data) -> [WorkspaceState]? {
        guard let items = payload(WorkspacesPayload.self, data)?.workspaces else { return nil }
        var seen = Set<String>()
        let result = items.compactMap { $0.value?.state }.filter { seen.insert($0.id).inserted }
        return result.isEmpty && !items.isEmpty ? nil : result
    }

    static func version(_ data: Data) -> OmniSpaceVersion? {
        guard let body = payload(VersionPayload.self, data), body.appVersion != nil || body.protocolVersion != nil else { return nil }
        // Every current baseline reports the same app version, so the commit is what identifies a build.
        let commit = identifier(body.gitHash)
        let version = identifier(body.appVersion).map { base in commit.map { "\(base)+\($0)" } ?? base }
        return OmniSpaceVersion(version: version, protocolVersion: body.protocolVersion)
    }

    struct Header: Decodable, Equatable {
        var kind: String?
        var channel: String?
        var ok: Bool?
        var code: String?
        enum Key: CodingKey { case kind, channel, ok, code }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            kind = Decoding.token(c.lenient(.kind))
            channel = Decoding.token(c.lenient(.channel))
            ok = c.lenient(.ok)
            code = Decoding.token(c.lenient(.code))
        }
    }

    private static func payload<P: Decodable>(_ type: P.Type, _ data: Data) -> P? {
        guard let response = try? JSONDecoder().decode(Response<P>.self, from: data), response.ok == true else { return nil }
        return response.result?.payload
    }

    private struct Response<P: Decodable>: Decodable {
        struct Result: Decodable { var payload: P }
        var ok: Bool?
        var result: Result?
    }

    private struct WindowsPayload: Decodable { var windows: [Lossy<Window>] }
    private struct DisplaysPayload: Decodable { var displays: [Lossy<Display>] }
    private struct WorkspacesPayload: Decodable { var workspaces: [Lossy<Workspace>] }
    private struct VersionPayload: Decodable {
        var appVersion: String?, gitHash: String?, protocolVersion: Int?
        enum Key: CodingKey { case appVersion, gitHash, protocolVersion }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            (appVersion, gitHash, protocolVersion) = (c.lenient(.appVersion), c.lenient(.gitHash), c.lenient(.protocolVersion))
        }
    }

    /// Keeps one malformed element from discarding the rest of its array.
    private struct Lossy<T: Decodable>: Decodable {
        var value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    private struct WorkspaceRef: Decodable {
        var rawName: String?
        enum Key: CodingKey { case rawName }
        init(from decoder: Decoder) throws { rawName = try decoder.container(keyedBy: Key.self).lenient(.rawName) }
        var name: String? { rawName.map { String($0.prefix(64)) } }
    }

    private struct DisplayRef: Decodable {
        var id: String?
        enum Key: CodingKey { case id }
        init(from decoder: Decoder) throws { id = Decoding.identifier(try decoder.container(keyedBy: Key.self).lenient(.id)) }
    }

    private struct AppRef: Decodable {
        var bundleId: String?
        enum Key: CodingKey { case bundleId }
        init(from decoder: Decoder) throws { bundleId = Decoding.identifier(try decoder.container(keyedBy: Key.self).lenient(.bundleId)) }
    }

    private struct Window: Decodable {
        var windowId: Int, pid: Int32
        var workspace: WorkspaceRef?, display: DisplayRef?, app: AppRef?, frame: Rect?
        var mode: String?, layoutReason: String?, hiddenReason: String?
        var isVisible: Bool?, isAppHidden: Bool?, columnIndex: Int?
        enum Key: CodingKey {
            case windowId, pid, workspace, display, app, frame, mode, layoutReason, hiddenReason, isVisible, isAppHidden, columnIndex
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            windowId = try c.decode(Int.self, forKey: .windowId)
            pid = try c.decode(Int32.self, forKey: .pid)
            (workspace, display, app, frame) = (c.lenient(.workspace), c.lenient(.display), c.lenient(.app), c.lenient(.frame))
            (mode, layoutReason, hiddenReason) = (c.lenient(.mode), c.lenient(.layoutReason), c.lenient(.hiddenReason))
            (isVisible, isAppHidden, columnIndex) = (c.lenient(.isVisible), c.lenient(.isAppHidden), c.lenient(.columnIndex))
        }
        func state(omniwmPid: Int32?) -> WindowState {
            let hosted = omniwmPid == pid
            // A hosted window's `bundleId` is a name chosen in the user's script, not a real bundle ID.
            return WindowState(
                windowId: windowId, pid: pid, bundleId: hosted ? nil : app?.bundleId, isHosted: hosted,
                workspace: workspace?.name, display: display?.id, frame: frame, mode: Decoding.token(mode),
                layoutReason: Decoding.token(layoutReason), isVisible: isVisible ?? false, isAppHidden: isAppHidden ?? false,
                hiddenReason: Decoding.token(hiddenReason), columnIndex: columnIndex)
        }
    }

    private struct Display: Decodable {
        var state: DisplayState
        enum Key: CodingKey { case id, uuid, name, isMain, frame, visibleFrame, activeWorkspace }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = Decoding.identifier(try c.decode(String.self, forKey: .id)) else {
                throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "display id")
            }
            let name: String? = c.lenient(.name)
            let active: WorkspaceRef? = c.lenient(.activeWorkspace)
            state = DisplayState(
                id: id, uuid: Decoding.identifier(c.lenient(.uuid)), name: name.map { String($0.prefix(128)) },
                isMain: c.lenient(.isMain) ?? false, frame: try c.decode(Rect.self, forKey: .frame),
                visibleFrame: try c.decode(Rect.self, forKey: .visibleFrame), activeWorkspace: active?.name)
        }
    }

    private struct Workspace: Decodable {
        var state: WorkspaceState
        enum Key: CodingKey { case id, rawName, layout, display, isVisible }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = Decoding.identifier(try c.decode(String.self, forKey: .id)) else {
                throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "workspace id")
            }
            let display: DisplayRef? = c.lenient(.display)
            state = WorkspaceState(
                id: id, rawName: String(try c.decode(String.self, forKey: .rawName).prefix(64)),
                layout: Decoding.token(c.lenient(.layout)), display: display?.id, isVisible: c.lenient(.isVisible) ?? false)
        }
    }
}

private extension KeyedDecodingContainer {
    /// nil for a missing, null or wrongly typed value.
    func lenient<T: Decodable>(_ key: Key) -> T? { (try? decodeIfPresent(T.self, forKey: key)) ?? nil }
}
