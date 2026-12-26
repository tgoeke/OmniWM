// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import Synchronization
import XCTest

final class GitHubReleaseServiceTests: XCTestCase, @unchecked Sendable {
    private final class ProtocolStub: URLProtocol {
        struct Response: Sendable {
            let data: Data
            var status = 200
            var headers: [String: String] = [:]
        }

        static let responses = Mutex<[URL: Response]>([:])
        static let requests = Mutex<[URLRequest]>([])

        override class func canInit(with request: URLRequest) -> Bool {
            request.url?.host?.hasSuffix(".example") == true
        }

        override class func canonicalRequest(for request: URLRequest) -> URLRequest {
            request
        }

        override func startLoading() {
            Self.requests.withLock { $0.append(request) }
            guard let url = request.url, let response = Self.responses.withLock({ $0[url] }) else {
                client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
                return
            }
            let httpResponse = HTTPURLResponse(
                url: url,
                statusCode: response.status,
                httpVersion: nil,
                headerFields: response.headers
            )!
            client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: response.data)
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private let refs = "git/matching-refs/tags/omnispacewm-v"

    func testDefaultServiceAsksOnlyThisProjectsRepository() {
        XCTAssertEqual(
            GitHubReleaseService().repositoryURL.absoluteString, "https://api.github.com/repos/tgoeke/OmniSpaceWM"
        )
    }

    func testReadsOwnTagsAndPreservesRequestHeaders() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        try respond(to: refs, in: service, with: [["ref": "refs/tags/omnispacewm-v0.7.7"]])
        try respond(to: "releases/tags/omnispacewm-v0.7.7", in: service, with: payload("omnispacewm-v0.7.7"))

        let release = try await service.fetchLatestRelease(forCanary: false)

        XCTAssertEqual(release?.tagName, "omnispacewm-v0.7.7")
        let requests = requests(for: service)
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests.first?.url, service.repositoryURL.appendingPathComponent(refs))
        for request in requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "OmniSpaceWM test")
        }
    }

    func testReleaseArchiveComesOnlyFromItsOwnDigestedAppAsset() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        let tag = "omnispacewm-v0.7.7"
        let download = "https://github.com/tgoeke/OmniSpaceWM/releases/download/\(tag)/"
        var json = payload(tag)
        json["assets"] = [
            [
                "name": "GhosttyKit.xcframework-v0.7.7.zip",
                "browser_download_url": download + "GhosttyKit.xcframework-v0.7.7.zip",
                "digest": "sha256:" + String(repeating: "b", count: 64)
            ],
            [
                "name": "OmniSpaceWM-v0.7.7.zip",
                "browser_download_url": download + "OmniSpaceWM-v0.7.7.zip",
                "digest": "sha256:" + String(repeating: "A", count: 64)
            ]
        ]
        try respond(to: refs, in: service, with: [["ref": "refs/tags/\(tag)"]])
        try respond(to: "releases/tags/\(tag)", in: service, with: json)

        let release = try await service.fetchLatestRelease(forCanary: false)

        XCTAssertEqual(release?.archive?.url.absoluteString, download + "OmniSpaceWM-v0.7.7.zip")
        XCTAssertEqual(release?.archive?.sha256, String(repeating: "a", count: 64))
    }

    func testFindsNewestOwnTagAndIgnoresAllOthers() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        let newest = "omnispacewm-v0.10.0"
        try respond(to: refs, in: service, with: [
            "refs/tags/omnispacewm-v0.9.10", "refs/tags/v99.0.0", "refs/tags/tools-v99.0.0",
            "refs/tags/omnispacewm-v99", "refs/tags/omnispacewm-v99.0.0-beta", "refs/tags/omnispacewm-vnext",
            "refs/heads/omnispacewm-v99.0.0", "refs/tags/\(newest)", "refs/tags/omnispacewm-v0.9.9"
        ].map { ["ref": $0] })
        try respond(to: "releases/tags/\(newest)", in: service, with: payload(newest))

        let release = try await service.fetchLatestRelease(forCanary: false)

        XCTAssertEqual(release?.tagName, newest)
        XCTAssertEqual(requests(for: service).compactMap(\.url), [
            service.repositoryURL.appendingPathComponent(refs),
            service.repositoryURL.appendingPathComponent("releases/tags/\(newest)")
        ])
    }

    func testSkipsUnpublishedTagsDraftsAndOtherReleaseTypes() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        let tags = (1 ... 6).reversed().map { "omnispacewm-v0.1.\($0)" }
        try respond(to: refs, in: service, with: tags.map { ["ref": "refs/tags/\($0)"] })
        try respond(to: "releases/tags/\(tags[0])", in: service, with: [:], status: 404)
        var draft = payload(tags[1])
        draft["draft"] = true
        try respond(to: "releases/tags/\(tags[1])", in: service, with: draft)
        try respond(to: "releases/tags/\(tags[2])", in: service, with: payload(tags[2], prerelease: true))
        var unpublished = payload(tags[3])
        unpublished["published_at"] = NSNull()
        try respond(to: "releases/tags/\(tags[3])", in: service, with: unpublished)
        try respond(to: "releases/tags/\(tags[4])", in: service, with: payload("tools-v0.1.2"))
        try respond(to: "releases/tags/\(tags[5])", in: service, with: payload(tags[5]))

        let release = try await service.fetchLatestRelease(forCanary: false)

        XCTAssertEqual(release?.tagName, tags[5])
        XCTAssertEqual(requests(for: service).count, 7)
    }

    func testNoPublishedReleaseReturnsNoUpdate() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        let tag = "omnispacewm-v0.1.0"
        for references in [[], [["ref": "refs/tags/tools-v1.0.0"]], [["ref": "refs/tags/\(tag)"]]] {
            try respond(to: refs, in: service, with: references)
            try respond(to: "releases/tags/\(tag)", in: service, with: [:], status: 404)
            let release = try await service.fetchLatestRelease(forCanary: false)
            XCTAssertNil(release)
        }
    }

    func testMissingRepositoryReturnsNoUpdate() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        try respond(to: refs, in: service, with: [:], status: 404)

        let release = try await service.fetchLatestRelease(forCanary: false)

        XCTAssertNil(release)
    }

    func testCanaryChannelOffersNothingAndAsksNobody() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }

        let release = try await service.fetchLatestRelease(forCanary: true)

        XCTAssertNil(release)
        XCTAssertTrue(requests(for: service).isEmpty)
    }

    func testHTTPFailureIsReportedInsteadOfFallingBack() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        let older = "omnispacewm-v0.1.0"
        let tag = "omnispacewm-v0.2.0"
        try respond(to: "releases/tags/\(older)", in: service, with: payload(older))
        try respond(to: "releases/tags/\(tag)", in: service, with: [:], status: 403)
        for refsStatus in [403, 200] {
            let references = [older, tag].map { ["ref": "refs/tags/\($0)"] }
            try respond(to: refs, in: service, with: references, status: refsStatus)
            do {
                _ = try await service.fetchLatestRelease(forCanary: false)
                XCTFail("Expected an HTTP error")
            } catch UpdateCoordinatorError.badStatus(403) {
            }
        }
    }

    func testRateLimitReportsItsResetAndTheNextCheckStillReachesGitHub() async throws {
        let service = service()
        defer { service.session.invalidateAndCancel() }
        let tag = "omnispacewm-v0.7.7"
        let reset = Date.distantFuture
        let headers = ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": String(Int(reset.timeIntervalSince1970))]
        for status in [403, 429] {
            for path in [refs, "releases/tags/\(tag)"] {
                try respond(to: refs, in: service, with: [["ref": "refs/tags/\(tag)"]])
                try respond(to: path, in: service, with: [:], status: status, headers: headers)
                do {
                    _ = try await service.fetchLatestRelease(forCanary: false)
                    XCTFail("Expected a rate limit error")
                } catch let error as CommunityGitHubBudget.Throttled {
                    XCTAssertEqual(error.until, reset)
                }
            }
        }

        try respond(to: refs, in: service, with: [["ref": "refs/tags/\(tag)"]])
        try respond(to: "releases/tags/\(tag)", in: service, with: payload(tag))
        let release = try await service.fetchLatestRelease(forCanary: false)

        XCTAssertEqual(release?.tagName, tag)
    }

    private func service() -> GitHubReleaseService {
        let base = URL(string: "https://\(UUID().uuidString.lowercased()).example/repos/tgoeke/OmniSpaceWM")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProtocolStub.self]
        addTeardownBlock {
            ProtocolStub.responses.withLock { $0 = $0.filter { $0.key.host != base.host } }
            ProtocolStub.requests.withLock { $0.removeAll { $0.url?.host == base.host } }
        }
        return GitHubReleaseService(
            session: URLSession(configuration: configuration),
            repositoryURL: base, userAgent: "OmniSpaceWM test"
        )
    }

    private func requests(for service: GitHubReleaseService) -> [URLRequest] {
        ProtocolStub.requests.withLock { $0.filter { $0.url?.host == service.repositoryURL.host } }
    }

    private func respond(
        to path: String, in service: GitHubReleaseService, with json: Any, status: Int = 200,
        headers: [String: String] = [:]
    ) throws {
        let data = try JSONSerialization.data(withJSONObject: json)
        ProtocolStub.responses.withLock {
            $0[service.repositoryURL.appendingPathComponent(path)] = .init(data: data, status: status, headers: headers)
        }
    }

    private func payload(_ tag: String, prerelease: Bool = false) -> [String: Any] {
        [
            "tag_name": tag, "name": tag, "body": "Release notes",
            "html_url": "https://github.com/tgoeke/OmniSpaceWM/releases/tag/\(tag)",
            "published_at": "2026-10-25T04:37:16Z", "draft": false,
            "prerelease": prerelease
        ]
    }
}
