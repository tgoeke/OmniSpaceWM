import Foundation
import GitHubRunner

/// The proof that this is one of GitHub's own Macs, which are deleted after each run. The code that adds displays cannot be
/// started without it. Our own virtual Mac does not count.
public struct GitHubsMac: Sendable {
    /// Nil on every other Mac.
    public init?(
        _ environment: [String: String] = ProcessInfo.processInfo.environment, virtualMachine: Bool = isVirtualMachine()
    ) {
        guard isGitHubRunner(environment, virtualMachine: virtualMachine, marked: false) else { return nil }
    }
}
