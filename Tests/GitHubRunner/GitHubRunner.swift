import Darwin
import Foundation

/// GitHub's own machines have both values. The virtual Mac of docs/virtual-mac.md, which does the same job, has the second
/// form of them.
public func isGitHubRunner(
    _ environment: [String: String] = ProcessInfo.processInfo.environment, virtualMac: Bool = isThrowawayVirtualMac()
) -> Bool {
    guard environment["GITHUB_ACTIONS"] == "true" else { return false }
    return switch environment["RUNNER_ENVIRONMENT"] {
    case "github-hosted": true
    case "self-hosted": virtualMac
    default: false
    }
}

/// The mark is in the prepared image, and macOS itself says whether it runs in a virtual machine.
/// `Scripts/throwaway-mac.sh` asks the same.
public func isThrowawayVirtualMac(
    mark: String = "/Library/Application Support/works.summitcode.omnispacewm/throwaway-virtual-mac"
) -> Bool {
    var present: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname("kern.hv_vmm_present", &present, &size, nil, 0) == 0, present == 1 else { return false }
    return FileManager.default.fileExists(atPath: mark)
}
