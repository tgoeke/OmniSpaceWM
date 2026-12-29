// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import SwiftUI
import XCTest

@MainActor
final class LaunchPermissionsTests: XCTestCase {
    private final class State {
        var accessibilityGranted = false
        var accessibilityLimited = false
        var inputMonitoringGranted = false
        var screenRecordingGranted = false
        var requested: [LaunchPermissionKind] = []
        var opened: [String] = []
    }

    func testRequiredPermissionMatrix() {
        for accessibilityGranted in [false, true] {
            for inputMonitoringGranted in [false, true] {
                let snapshot = LaunchPermissionSnapshot(
                    accessibilityGranted: accessibilityGranted,
                    inputMonitoringGranted: inputMonitoringGranted,
                    screenRecordingGranted: false
                )
                XCTAssertEqual(
                    snapshot.requiredGranted,
                    accessibilityGranted && inputMonitoringGranted
                )
            }
        }
    }

    func testScreenRecordingIsOptional() {
        let snapshot = LaunchPermissionSnapshot(
            accessibilityGranted: true,
            inputMonitoringGranted: true,
            screenRecordingGranted: false
        )

        XCTAssertTrue(snapshot.requiredGranted)
        XCTAssertFalse(snapshot.allGranted)
    }

    func testDeclinedScreenRecordingSkipsPromptOnlyWhenRequiredPermissionsAreGranted() {
        let expectations: [[Bool]: Bool] = [
            [true, true, false, false]: true,
            [true, true, false, true]: false,
            [true, true, true, false]: false,
            [true, true, true, true]: false,
            [false, true, false, true]: true,
            [true, false, true, true]: true,
            [false, false, false, true]: true
        ]
        for (flags, expected) in expectations {
            let snapshot = LaunchPermissionSnapshot(
                accessibilityGranted: flags[0],
                inputMonitoringGranted: flags[1],
                screenRecordingGranted: flags[2]
            )
            XCTAssertEqual(snapshot.needsPrompt(screenRecordingDeclined: flags[3]), expected, "\(flags)")
        }
    }

    func testRequestRoutesToSelectedPermissionAndRefreshes() {
        let state = State()
        let model = LaunchPermissionsModel(environment: environment(state), runtimeState: runtimeState())

        model.request(.inputMonitoring)
        XCTAssertEqual(state.requested, [.inputMonitoring])
        XCTAssertFalse(model.snapshot.inputMonitoringGranted)

        state.inputMonitoringGranted = true
        model.refresh()
        XCTAssertTrue(model.snapshot.inputMonitoringGranted)
    }

    func testPrimaryActionDescribesOptionalDegradation() {
        let state = State()
        state.accessibilityGranted = true
        state.inputMonitoringGranted = true
        let model = LaunchPermissionsModel(environment: environment(state), runtimeState: runtimeState())

        XCTAssertEqual(model.primaryActionTitle, "Continue Without Screen Recording")

        state.screenRecordingGranted = true
        model.refresh()
        XCTAssertEqual(model.primaryActionTitle, "Start OmniSpaceWM")
    }

    func testConfirmStartPersistsDeclineOnlyOnceRequiredPermissionsAreGranted() {
        let state = State()
        state.accessibilityGranted = true
        let directory = temporaryDirectory()
        let model = LaunchPermissionsModel(
            environment: environment(state),
            runtimeState: RuntimeStateStore(directory: directory, deferSaves: false)
        )
        model.screenRecordingDeclined = true

        XCTAssertFalse(model.confirmStart())
        XCTAssertFalse(RuntimeStateStore(directory: directory, deferSaves: false).screenRecordingPromptDeclined)

        state.inputMonitoringGranted = true
        XCTAssertTrue(model.confirmStart())
        let reopened = RuntimeStateStore(directory: directory, deferSaves: false)
        XCTAssertTrue(reopened.screenRecordingPromptDeclined)
        XCTAssertFalse(LaunchPermissionsModel(environment: environment(state), runtimeState: reopened).needsPrompt)
    }

    func testOpenSettingsOpensTheListOfThePermissionAndRequestsNothing() {
        let state = State()
        let model = LaunchPermissionsModel(environment: environment(state), runtimeState: runtimeState())

        LaunchPermissionKind.allCases.forEach(model.openSettings)

        XCTAssertEqual(state.opened, [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
        ])
        XCTAssertEqual(state.requested, [])
    }

    func testDataLinkOpensThePageOfTheGuide() {
        let state = State()
        let model = LaunchPermissionsModel(environment: environment(state), runtimeState: runtimeState())

        model.openDataPage()

        XCTAssertEqual(
            state.opened,
            ["https://github.com/tgoeke/OmniSpaceWM/blob/docs/guide/permissions-and-data.md"]
        )
    }

    func testPermissionForSomeAppsStartsWithoutAskingAgain() {
        let state = State()
        state.accessibilityGranted = true
        state.accessibilityLimited = true
        state.inputMonitoringGranted = true
        state.screenRecordingGranted = true
        let model = LaunchPermissionsModel(environment: environment(state), runtimeState: runtimeState())

        XCTAssertTrue(model.snapshot.accessibilityLimited)
        XCTAssertFalse(model.needsPrompt)
        XCTAssertTrue(model.confirmStart())
        XCTAssertEqual(state.requested, [])
        XCTAssertEqual(state.opened, [])
    }

    func testLosingThePermissionAsksOnlyWhenTheButtonIsClicked() {
        let state = State()
        state.accessibilityGranted = true
        state.inputMonitoringGranted = true
        let model = LaunchPermissionsModel(environment: environment(state), runtimeState: runtimeState())

        state.accessibilityGranted = false
        model.refresh()
        XCTAssertFalse(model.confirmStart())
        XCTAssertFalse(model.snapshot.accessibilityGranted)
        XCTAssertEqual(state.requested, [])

        model.request(.accessibility)
        XCTAssertEqual(state.requested, [.accessibility])
    }

    func testEveryStateFitsWithoutScrollingAtTheNormalSize() throws {
        for list in OmniSpaceControlList.allCases {
            for (name, granted, limited) in [
                ("missing", false, false), ("some-apps", true, true), ("granted", true, false)
            ] where !limited || list.offersChoiceOfApps {
                let state = State()
                state.accessibilityGranted = granted
                state.accessibilityLimited = limited
                state.inputMonitoringGranted = granted
                let model = LaunchPermissionsModel(
                    environment: environment(state, list: list), runtimeState: runtimeState()
                )
                for dark in [false, true] {
                    try checkFit(model, name: "\(list)-\(name)-\(dark ? "dark" : "light")", dark: dark)
                }
            }
        }
    }

    func testButtonsStayInTheWindowOnALowDisplay() throws {
        let model = LaunchPermissionsModel(environment: environment(State()), runtimeState: runtimeState())
        let (window, host) = hostedView(model, size: LaunchPermissionsView.minimumSize)
        defer { window.close() }

        XCTAssertEqual(host.frame.size, LaunchPermissionsView.minimumSize)
        let scrollView = try XCTUnwrap(scrollView(in: host))
        let visible = scrollView.convert(scrollView.bounds, to: host)
        XCTAssertTrue(host.bounds.contains(visible))
        XCTAssertLessThan(visible.height, LaunchPermissionsView.minimumSize.height - 100)
        XCTAssertGreaterThan(try XCTUnwrap(scrollView.documentView).frame.height, visible.height)
    }

    private func checkFit(_ model: LaunchPermissionsModel, name: String, dark: Bool) throws {
        let (window, host) = hostedView(model, size: LaunchPermissionsView.normalSize, dark: dark)
        defer { window.close() }

        XCTAssertEqual(host.frame.size, LaunchPermissionsView.normalSize, name)
        let scrollView = try XCTUnwrap(scrollView(in: host), name)
        let content = try XCTUnwrap(scrollView.documentView, name)
        XCTAssertGreaterThan(content.frame.height, 0, name)
        XCTAssertLessThanOrEqual(content.frame.height, scrollView.contentView.bounds.height, name)

        guard let directory = ProcessInfo.processInfo.environment["OMNIWM_PERMISSIONS_PREVIEW_DIR"] else { return }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: folder.appendingPathComponent(name + ".png"))
    }

    private func hostedView(
        _ model: LaunchPermissionsModel, size: NSSize, dark: Bool = false
    ) -> (NSWindow, NSHostingView<LaunchPermissionsView>) {
        let host = NSHostingView(rootView: LaunchPermissionsView(model: model, onStart: {}, onQuit: {}))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return (window, host)
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView { return scrollView }
        return view.subviews.lazy.compactMap { self.scrollView(in: $0) }.first
    }

    private func temporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LaunchPermissionsTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func runtimeState() -> RuntimeStateStore {
        RuntimeStateStore(directory: temporaryDirectory(), deferSaves: false)
    }

    private func environment(
        _ state: State, list: OmniSpaceControlList = .protectionOverride
    ) -> LaunchPermissionEnvironment {
        LaunchPermissionEnvironment(
            controlList: list,
            accessibilityGranted: { state.accessibilityGranted },
            accessibilityLimited: { state.accessibilityLimited },
            requestAccessibility: { state.requested.append(.accessibility) },
            inputMonitoringGranted: { state.inputMonitoringGranted },
            requestInputMonitoring: { state.requested.append(.inputMonitoring) },
            screenRecordingGranted: { state.screenRecordingGranted },
            requestScreenRecording: { state.requested.append(.screenRecording) },
            openURL: { state.opened.append($0.absoluteString) }
        )
    }
}
