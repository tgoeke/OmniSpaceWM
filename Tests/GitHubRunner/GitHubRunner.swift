import Darwin
import Foundation

/// GitHub's own machines, and the virtual Mac of docs/virtual-mac.md, which does the same job. Both are virtual machines, so a
/// real Mac is never one of them. `Scripts/throwaway-mac.sh` asks the same.
public func isGitHubRunner(
    _ environment: [String: String] = ProcessInfo.processInfo.environment, virtualMachine: Bool = isVirtualMachine(),
    marked: Bool = hasThrowawayMark()
) -> Bool {
    guard virtualMachine, environment["GITHUB_ACTIONS"] == "true" else { return false }
    return switch environment["RUNNER_ENVIRONMENT"] {
    case "github-hosted": true
    case "self-hosted": marked
    default: false
    }
}

/// What macOS itself says.
public func isVirtualMachine() -> Bool {
    var present: Int32 = 0
    var size = MemoryLayout<Int32>.size
    return sysctlbyname("kern.hv_vmm_present", &present, &size, nil, 0) == 0 && present == 1
}

/// The mark is in the prepared image.
public func hasThrowawayMark(
    at path: String = "/Library/Application Support/works.summitcode.omnispacewm/throwaway-virtual-mac"
) -> Bool {
    FileManager.default.fileExists(atPath: path)
}
