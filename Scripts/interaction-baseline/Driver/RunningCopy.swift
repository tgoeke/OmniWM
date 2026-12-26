// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

enum OmniWMProcess {
    static let executableName = "OmniWM"
    static let packagedExecutableName = "OmniSpaceWM"
    static let packagedBundleIdentifier = "works.summitcode.omnispacewm"
    static let executableNames: Set = [executableName, packagedExecutableName]
}

struct RunningCopy {
    let pid: pid_t
    let bundleIdentifier: String?
    let executable: URL?
    var application: NSRunningApplication?

    func mayBeQuit(benchmark: URL) -> Bool {
        if let bundleIdentifier { return bundleIdentifier == OmniWMProcess.packagedBundleIdentifier }
        guard let path = executable?.resolvingSymlinksInPath().path, !path.contains(".app/") else { return false }
        return path == benchmark.resolvingSymlinksInPath().path
    }
}
