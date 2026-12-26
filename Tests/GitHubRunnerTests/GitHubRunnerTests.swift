import GitHubRunner
import Testing

@Suite struct GitHubRunnerTests {
    private let hosted = ["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted"]
    private let ours = ["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "self-hosted"]

    @Test func onlyAJobOnAMachineOfGitHubCounts() {
        #expect(isGitHubRunner(hosted, virtualMachine: true, marked: false))
        for environment in [
            [:], ["CI": "true"], ["GITHUB_ACTIONS": "true"], ["RUNNER_ENVIRONMENT": "github-hosted"],
            ["RUNNER_ENVIRONMENT": "self-hosted"],
        ] { #expect(!isGitHubRunner(environment, virtualMachine: true, marked: true), "\(environment)") }
    }

    @Test func ourVirtualMacNeedsTheMark() {
        #expect(isGitHubRunner(ours, virtualMachine: true, marked: true))
        #expect(!isGitHubRunner(ours, virtualMachine: true, marked: false))
        #expect(!hasThrowawayMark(at: "/nonexistent/throwaway-virtual-mac"))
    }

    @Test func aRealMacNeverCounts() {
        for environment in [hosted, ours] { #expect(!isGitHubRunner(environment, virtualMachine: false, marked: true), "\(environment)") }
    }

    /// `Scripts/list-skipped-tests.sh` fails if it does not find this one.
    @Test(.disabled(if: isGitHubRunner(), "It is always skipped on GitHub, to show that this list works"))
    func skippedOnGitHubToShowThatTheListWorks() {
        #expect(!isGitHubRunner())
    }
}
