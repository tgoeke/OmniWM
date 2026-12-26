// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

public enum IPCSocketPath {
    public static let environmentKey = "OMNIWM_SOCKET"
    public static let secretSuffix = ".secret"
    static let overrideSuffix = ".omnispacewm"

    public static func resolvedPath(
        override: String? = getenv(environmentKey).map { String(cString: $0) }
    ) -> String {
        if let override, !override.isEmpty {
            return override + overrideSuffix
        }

        return URL.applicationSupportDirectory
            .appendingPathComponent("works.summitcode.omnispacewm", isDirectory: true)
            .appendingPathComponent("ipc.sock", isDirectory: false)
            .path
    }

    public static func secretPath(forSocketPath socketPath: String) -> String {
        socketPath + secretSuffix
    }
}
