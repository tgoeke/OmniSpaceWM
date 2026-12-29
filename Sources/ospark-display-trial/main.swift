import AppKit
import OmniSpaceParkMac
import OmniSpaceParkSettings
import OmniSpaceParkTrial

/// The first thing that happens is the question whether this is one of GitHub's Macs. No option can change the answer.
exit(
    DisplayTrial.start(
        on: GitHubsMac(), settings: { SettingsFile.fromStarter().settings }, say: { sayLast($0, to: STDOUT_FILENO) },
        mac: RunningTrialMac.init))
