import GitHubRunner
import Testing

@Suite struct GitHubRunnerTests {
    @Test func onlyAMachineOfGitHubCounts() {
        #expect(isGitHubRunner(["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted"]))
        for environment in [
            [:], ["CI": "true"], ["GITHUB_ACTIONS": "true"], ["RUNNER_ENVIRONMENT": "github-hosted"],
            ["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "self-hosted"],
        ] { #expect(!isGitHubRunner(environment), "\(environment)") }
    }

    /// `Scripts/list-skipped-tests.sh` fails if it does not find this one.
    @Test(.disabled(if: isGitHubRunner(), "It is always skipped on GitHub, to show that this list works"))
    func skippedOnGitHubToShowThatTheListWorks() {
        #expect(!isGitHubRunner())
    }
}
