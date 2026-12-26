import Foundation

/// Only GitHub's own machines have both values.
public func isGitHubRunner(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
    environment["GITHUB_ACTIONS"] == "true" && environment["RUNNER_ENVIRONMENT"] == "github-hosted"
}
