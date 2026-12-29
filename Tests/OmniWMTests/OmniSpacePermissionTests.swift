// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

@MainActor
final class OmniSpacePermissionTests: XCTestCase {
    func testEachVersionOfMacOSHasItsList() {
        let expected: [(Int, Int, OmniSpaceControlList)] = [
            (26, 0, .accessibility), (26, 9, .accessibility),
            (27, 0, .deviceControl), (27, 2, .deviceControl),
            (27, 3, .protectionOverride), (27, 4, .protectionOverride), (28, 0, .protectionOverride)
        ]
        for (major, minor, list) in expected {
            let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
            XCTAssertEqual(OmniSpaceControlList.list(for: version), list, "\(major).\(minor)")
        }
        XCTAssertEqual(LaunchPermissionKind.accessibility.title(in: .accessibility), "Accessibility")
        XCTAssertEqual(LaunchPermissionKind.accessibility.title(in: .deviceControl), "Device Control and Data Access")
        XCTAssertEqual(
            LaunchPermissionKind.accessibility.title(in: .protectionOverride), "System & App Protection Override"
        )
    }

    func testTheRiskIsStatedBeforeTheUse() throws {
        let detail = LaunchPermissionKind.accessibility.detail
        let risk = try XCTUnwrap(detail.range(of: "fully control your Mac"))
        let data = try XCTUnwrap(detail.range(of: "all of your data"))
        let use = try XCTUnwrap(detail.range(of: "OmniSpaceWM uses it"))
        XCTAssertLessThan(risk.lowerBound, use.lowerBound)
        XCTAssertLessThan(data.lowerBound, use.lowerBound)
    }

    func testBothOptionsAreExplainedOnlyWhereMacOSOffersThem() {
        XCTAssertEqual(
            OmniSpacePermissionTexts.choices.map(\.name), ["Choose Apps", "Override System Protections"]
        )
        XCTAssertEqual(
            OmniSpaceControlList.allCases.filter(\.offersChoiceOfApps), [.protectionOverride]
        )
    }

    func testRunningAppsWithoutPermissionAreNamedOnce() {
        let apps = controlledApps(allowed: ["b.allowed"], running: [
            .init(name: "Zeta", bundleID: "z"), .init(name: "Allowed", bundleID: "b.allowed"),
            .init(name: "Alpha", bundleID: "a"), .init(name: "Alpha", bundleID: "a")
        ])
        XCTAssertEqual(apps.appsWithoutPermission(), ["Alpha", "Zeta"])
    }

    func testNoAppIsCheckedWhenAllOrNoneAreAllowed() {
        for (trusted, all) in [(true, true), (false, false)] {
            let apps = OmniSpaceControlledApps(
                isTrusted: { trusted },
                controlsAllApps: { all },
                mayControl: { _ in
                    XCTFail("No app may be checked")
                    return false
                },
                runningApps: { [.init(name: "Alpha", bundleID: "a")] }
            )
            XCTAssertFalse(apps.isLimited)
            XCTAssertEqual(apps.appsWithoutPermission(), [])
        }
    }

    func testAppsWithoutADockIconCountOnlyWithAWindow() {
        XCTAssertTrue(OmniSpaceControlledApps.isEligible(.regular, hasWindow: false))
        XCTAssertTrue(OmniSpaceControlledApps.isEligible(.accessory, hasWindow: true))
        XCTAssertFalse(OmniSpaceControlledApps.isEligible(.accessory, hasWindow: false))
        XCTAssertFalse(OmniSpaceControlledApps.isEligible(.prohibited, hasWindow: true))
    }

    func testWelcomeSaysHowToAddAppsWhenOnlySomeAreAllowed() {
        for kind in [LaunchPermissionKind.accessibility, .inputMonitoring] {
            XCTAssertEqual(WelcomeSystemChecks.detail(kind, limited: false), kind.detail)
        }
        XCTAssertTrue(
            WelcomeSystemChecks.detail(.accessibility, limited: true).hasSuffix(OmniSpacePermissionTexts.limitedHelp)
        )
        XCTAssertEqual(
            WelcomeSystemChecks.detail(.inputMonitoring, limited: true), LaunchPermissionKind.inputMonitoring.detail
        )
    }

    func testOnlyTheExplainedButtonAsksForControl() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let asking = try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .filter {
                try String(contentsOf: $0, encoding: .utf8)
                    .localizedCaseInsensitiveContains("axTrustedCheckOptionPrompt")
            }
            .map(\.lastPathComponent)
        XCTAssertEqual(asking.sorted(), ["AXTrustedPrompt.swift", "LaunchPermissionsWindowController.swift"])
    }

    func testTheDataTextNamesStylesAndIsNotStricterThanTheCheck() {
        XCTAssertTrue(OmniSpacePermissionTexts.data.contains("styles that you installed"))
        XCTAssertTrue(OmniSpacePermissionTexts.data.contains("usually at most once a day"))
    }

    func testWindowsOfAnAppThatLosesPermissionAreReleasedUnlessParked() throws {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniSpacePermissionRelease")
        defer { controller.layoutRefreshController.resetState() }
        let manager = controller.workspaceManager
        let workspace = try XCTUnwrap(manager.workspaceId(for: "1", createIfMissing: true))
        let allowed = WindowToken(pid: 73_001, windowId: 73_002)
        let visible = WindowToken(pid: 73_003, windowId: 73_004)
        let parked = WindowToken(pid: 73_003, windowId: 73_005)
        for token in [allowed, visible, parked] {
            manager.addWindow(
                WindowAdmissionTestSupport.axRef(for: token), pid: token.pid, windowId: token.windowId, to: workspace
            )
        }
        manager.setHiddenState(
            HiddenState(proportionalPosition: .zero, referenceMonitorId: nil, reason: .workspaceInactive), for: parked
        )
        let bundleID: (pid_t) -> String? = { $0 == allowed.pid ? "a" : "b" }

        controller.releaseWindowsWithoutPermission(controlledApps(allowed: ["a", "b"], running: []), bundleID: bundleID)
        XCTAssertNotNil(manager.entry(for: visible))

        controller.releaseWindowsWithoutPermission(controlledApps(allowed: ["a"], running: []), bundleID: bundleID)
        XCTAssertNotNil(manager.entry(for: allowed))
        XCTAssertNil(manager.entry(for: visible))
        XCTAssertNotNil(manager.entry(for: parked))
    }

    func testDiagnosticsSayHowToAddApps() throws {
        let running = [OmniSpaceControlledApps.App(name: "Alpha", bundleID: "a"), .init(name: "Beta", bundleID: "b")]
        let issue = try XCTUnwrap(limitedIssue(controlledApps(allowed: [], running: running)))

        XCTAssertEqual(issue.severity, .warning)
        XCTAssertEqual(issue.title, issue.localizedTitle)
        XCTAssertEqual(issue.localizedMessage, "OmniSpaceWM has no permission to control Alpha or Beta.")
        XCTAssertEqual(issue.message, issue.localizedMessage)
        XCTAssertTrue(issue.localizedRemediation.contains("Always"))
        XCTAssertEqual(issue.remediation, issue.localizedRemediation)
        XCTAssertEqual(
            issue.systemSettingsURLString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        )
        XCTAssertNil(try limitedIssue(controlledApps(allowed: ["a", "b"], running: running)))
    }

    private func limitedIssue(_ apps: OmniSpaceControlledApps) throws -> DiagnosticsIssue? {
        let directory = TestTemporaryDirectory.make(prefix: "OmniSpacePermissionTests")
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false),
            runtimeState: RuntimeStateStore(directory: directory, deferSaves: false)
        )
        return DiagnosticsIssueAggregator.applicableIssues(
            controller: WMController(settings: settings, diagnosticsDirectory: directory),
            systemHotkeyQuery: { _ in false },
            controlledApps: apps
        ).first { $0.id == "accessibility-limited" }
    }

    private func controlledApps(
        allowed: Set<String>, running: [OmniSpaceControlledApps.App]
    ) -> OmniSpaceControlledApps {
        OmniSpaceControlledApps(
            isTrusted: { true },
            controlsAllApps: { false },
            mayControl: { allowed.contains($0) },
            runningApps: { running }
        )
    }
}
