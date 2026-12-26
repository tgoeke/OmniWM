// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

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

    func mayBeQuit(benchmark: URL) -> Bool {
        bundleIdentifier == OmniWMProcess.packagedBundleIdentifier
            || executable?.resolvingSymlinksInPath().path == benchmark.resolvingSymlinksInPath().path
    }
}
