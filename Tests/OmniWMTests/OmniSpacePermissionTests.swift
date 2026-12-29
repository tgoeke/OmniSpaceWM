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
        let window = "LaunchPermissionsWindowController.swift"
        for (text, files) in [
            ("axTrustedCheckOptionPrompt", ["AXTrustedPrompt.swift", window]),
            ("requestAccessibility", [window]),
            (".request(kind)", ["OmniSpacePermissionViews.swift"]),
            (".request(.accessibility)", [])
        ] {
            XCTAssertEqual(try sourceFiles(containing: text), files, text)
        }
    }

    private func sourceFiles(containing text: String) throws -> [String] {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .filter { try String(contentsOf: $0, encoding: .utf8).localizedCaseInsensitiveContains(text) }
            .map(\.lastPathComponent).sorted()
    }

    func testTheDataTextNamesStylesAndIsNotStricterThanTheCheck() {
        XCTAssertTrue(OmniSpacePermissionTexts.data.contains("styles that you installed"))
        XCTAssertTrue(OmniSpacePermissionTexts.data.contains("usually at most once a day"))
    }

    func testNoAppMayBeControlledWithoutThePermission() {
        let apps = OmniSpaceControlledApps(
            isTrusted: { false }, controlsAllApps: { true }, mayControl: { _ in true }, runningApps: { [] }
        )
        XCTAssertTrue(apps.excludes("a"))
    }

    func testWindowsOfAnAppThatLosesPermissionReturnAndAreReleased() throws {
        let fixture = try parkedFixture()
        let manager = fixture.controller.workspaceManager
        var moved: [WindowToken: CGRect] = [:]
        func release(allowed: Set<String>) {
            fixture.controller.releaseWindowsWithoutPermission(
                controlledApps(allowed: allowed, running: []),
                bundleID: { $0 == fixture.allowed.pid ? "a" : "b" },
                move: {
                    for position in $0 { moved[position.token] = position.frame }
                    return .submitted
                }
            )
        }

        release(allowed: ["a", "b"])
        XCTAssertEqual(moved, [:])
        XCTAssertEqual(manager.allEntries().count, 5)

        release(allowed: ["a"])
        XCTAssertEqual(Set(moved.keys), [fixture.parked, fixture.stranded])
        for frame in moved.values { XCTAssertTrue(fixture.monitor.visibleFrame.contains(frame)) }
        XCTAssertEqual(manager.allEntries().map(\.token), [fixture.allowed])
        XCTAssertNotNil(manager.hiddenState(for: fixture.allowed))
    }

    func testParkedWindowsReturnAndKeepTheirWorkspaceWhenThePermissionIsTakenAway() throws {
        let fixture = try parkedFixture()
        let manager = fixture.controller.workspaceManager
        var moved: [WindowToken] = []

        fixture.controller.returnParkedWindows {
            moved += $0.map(\.token)
            return .submitted
        }

        XCTAssertEqual(Set(moved), [fixture.allowed, fixture.parked, fixture.stranded])
        XCTAssertEqual(manager.allEntries().count, 5)
        XCTAssertTrue(manager.allEntries().allSatisfy { $0.hiddenState == nil })
    }

    func testAParkedWindowIsKeptUntilItCanReturn() throws {
        let fixture = try parkedFixture()
        let manager = fixture.controller.workspaceManager
        var moved: [WindowToken] = []
        var result = SkyLight.TransactionSubmissionResult.submitted
        func release() {
            fixture.controller.releaseWindowsWithoutPermission(
                controlledApps(allowed: ["a"], running: []),
                bundleID: { $0 == fixture.allowed.pid ? "a" : "b" },
                move: {
                    moved = $0.map(\.token)
                    return result
                }
            )
        }
        func showDesktop(_ current: UInt64) {
            manager.commitSpaceTopology(SpaceTopology(
                displays: [.init(displayIdentifier: "73000", spaceIds: [1, 2], currentSpaceId: current)],
                activeSpaceId: current, windowSpace: [fixture.parked.windowId: 1]
            ))
        }

        showDesktop(2)
        release()
        XCTAssertFalse(moved.contains(fixture.parked))
        XCTAssertNotNil(manager.hiddenState(for: fixture.parked))

        showDesktop(1)
        result = .unavailable
        release()
        XCTAssertEqual(moved, [fixture.parked])
        XCTAssertNotNil(manager.hiddenState(for: fixture.parked))

        result = .submitted
        release()
        XCTAssertEqual(moved, [fixture.parked])
        XCTAssertNil(manager.entry(for: fixture.parked))
    }

    private struct ParkedFixture {
        let controller: WMController
        let monitor: Monitor
        let allowed = WindowToken(pid: 73_001, windowId: 73_002)
        let visible = WindowToken(pid: 73_003, windowId: 73_004)
        let parked = WindowToken(pid: 73_003, windowId: 73_005)
        /// Offscreen, but its hidden state is gone because its return was refused.
        let stranded = WindowToken(pid: 73_003, windowId: 73_006)
        /// Put offscreen by its own app.
        let putAway = WindowToken(pid: 73_003, windowId: 73_007)
    }

    private func parkedFixture() throws -> ParkedFixture {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniSpacePermissionRelease")
        addTeardownBlock { @MainActor in controller.layoutRefreshController.resetState() }
        let manager = controller.workspaceManager
        let frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let monitor = Monitor(
            id: .init(displayId: 73_000), displayId: 73_000, frame: frame, visibleFrame: frame,
            hasNotch: false, name: "Test", isMain: true
        )
        manager.applyMonitorConfigurationChange([monitor])
        let workspace = try XCTUnwrap(manager.activeWorkspaceOrFirst(on: monitor.id)).id
        let fixture = ParkedFixture(controller: controller, monitor: monitor)
        for token in [fixture.allowed, fixture.visible, fixture.parked, fixture.stranded, fixture.putAway] {
            manager.addWindow(
                WindowAdmissionTestSupport.axRef(for: token), pid: token.pid, windowId: token.windowId, to: workspace
            )
        }
        for token in [fixture.allowed, fixture.parked, fixture.stranded] {
            manager.setHiddenState(
                HiddenState(proportionalPosition: .zero, referenceMonitorId: monitor.id, reason: .workspaceInactive),
                for: token
            )
        }
        controller.layoutRefreshController.fastFrameProvider = { token, _ in
            CGRect(x: token == fixture.visible ? 100 : 1199, y: 100, width: 400, height: 300)
        }
        for token in [fixture.stranded, fixture.putAway] { _ = manager.setWindowMode(.floating, for: token) }
        manager.setFloatingState(.init(
            lastFrame: CGRect(x: 150, y: 180, width: 400, height: 300), normalizedOrigin: nil,
            referenceMonitorId: monitor.id, restoreToFloating: true
        ), for: fixture.stranded)
        controller.layoutRefreshController.restoreWorkspaceInactiveFloatingWindows(activeWorkspaceIds: [workspace])
        XCTAssertNil(manager.hiddenState(for: fixture.stranded))
        return fixture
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
