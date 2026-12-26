// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

enum OmniSpaceAbout {
    static let name = "OmniSpaceWM"
    static let statement =
        "OmniSpaceWM is an independent remix based on OmniWM and Spaceman. It is not an official version of either, and neither project supports it."
    static let license =
        "OmniSpaceWM is free software under the GNU General Public License, version 2. OmniWM is copyright © 2026 OmniNull."
    static let links = [
        (title: "OmniSpaceWM on GitHub", address: "https://github.com/tgoeke/OmniSpaceWM"),
        (title: "OmniWM, the original project", address: "https://github.com/OmniNull/OmniWM"),
        (title: "Spaceman, the source of ideas", address: "https://github.com/anomalyco/spaceman")
    ]
}

@MainActor
final class OmniSpaceAboutWindowController {
    private let presenter: HostedWindowPresenter

    init(ownedWindowRegistry: OwnedWindowRegistry = .shared) {
        presenter = HostedWindowPresenter(ownedWindowRegistry: ownedWindowRegistry)
    }

    func show() {
        let view = OmniSpaceAboutView(version: Bundle.main.appVersion)
        let size = NSHostingView(rootView: view).fittingSize
        presenter.present(
            title: "About \(OmniSpaceAbout.name)",
            styleMask: [.titled, .closable],
            contentSize: size,
            minSize: size,
            content: { view }
        )
    }
}

struct OmniSpaceAboutView: View {
    let version: String?

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)
            Text(OmniSpaceAbout.name)
                .font(.system(size: 24, weight: .bold))
            if let version {
                Text("Version \(version)")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text(OmniSpaceAbout.statement)
            VStack(spacing: 6) {
                ForEach(OmniSpaceAbout.links, id: \.address) { link in
                    if let url = URL(string: link.address) {
                        Link(link.title, destination: url)
                    }
                }
            }
            Text(OmniSpaceAbout.license)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 420)
    }
}
