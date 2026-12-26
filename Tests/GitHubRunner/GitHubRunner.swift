import Foundation

/// GitHub sets both on its own machines only. On a Mac of your own, a runner has "self-hosted" in the second one.
public func isGitHubRunner(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
    environment["GITHUB_ACTIONS"] == "true" && environment["RUNNER_ENVIRONMENT"] == "github-hosted"
}
