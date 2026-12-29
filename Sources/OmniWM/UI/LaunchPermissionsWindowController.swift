// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ApplicationServices
import CoreGraphics
import Observation
import SwiftUI

enum LaunchPermissionKind: CaseIterable, Identifiable {
    case accessibility
    case inputMonitoring
    case screenRecording

    var id: Self {
        self
    }

    var isRequired: Bool {
        self != .screenRecording
    }

    var title: String {
        title(in: .current)
    }

    func title(in list: OmniSpaceControlList) -> String {
        switch self {
        case .accessibility: list.name
        case .inputMonitoring: "Input Monitoring"
        case .screenRecording: "Screen & System Audio Recording"
        }
    }

    var systemImage: String {
        switch self {
        case .accessibility: "macwindow"
        case .inputMonitoring: "keyboard"
        case .screenRecording: "rectangle.inset.filled"
        }
    }

    var detail: String {
        switch self {
        case .accessibility:
            "An app with this permission can fully control your Mac and your apps, and gain access to all of your data. OmniSpaceWM uses it to read window titles, to focus, arrange and close windows, and to operate menus and notifications."
        case .inputMonitoring:
            "An app with this permission can see what you type in all apps. macOS hides only typing that an app protects, such as in most password fields. OmniSpaceWM uses it for keyboard shortcuts, the mouse and the trackpad."
        case .screenRecording:
            "An app with this permission can record your screen and the sound of your Mac. OmniSpaceWM uses it for pictures of windows, the desktop and menu bar icons. You may have to restart OmniSpaceWM afterward."
        }
    }

    var settingsURL: URL? {
        let address = switch self {
        case .accessibility: "com.apple.preference.security?Privacy_Accessibility"
        case .inputMonitoring: "com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent"
        case .screenRecording: "com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
        }
        return URL(string: "x-apple.systempreferences:\(address)")
    }
}

struct LaunchPermissionSnapshot: Equatable {
    var accessibilityGranted: Bool
    var accessibilityLimited = false
    var inputMonitoringGranted: Bool
    var screenRecordingGranted: Bool

    var requiredGranted: Bool {
        accessibilityGranted && inputMonitoringGranted
    }

    var allGranted: Bool {
        requiredGranted && screenRecordingGranted
    }

    func needsPrompt(screenRecordingDeclined: Bool) -> Bool {
        !requiredGranted || !(screenRecordingGranted || screenRecordingDeclined)
    }

    func isGranted(_ kind: LaunchPermissionKind) -> Bool {
        switch kind {
        case .accessibility: accessibilityGranted
        case .inputMonitoring: inputMonitoringGranted
        case .screenRecording: screenRecordingGranted
        }
    }
}

struct LaunchPermissionEnvironment {
    var controlList = OmniSpaceControlList.current
    let accessibilityGranted: @MainActor () -> Bool
    let accessibilityLimited: @MainActor () -> Bool
    let requestAccessibility: @MainActor () -> Void
    let inputMonitoringGranted: @MainActor () -> Bool
    let requestInputMonitoring: @MainActor () -> Void
    let screenRecordingGranted: @MainActor () -> Bool
    let requestScreenRecording: @MainActor () -> Void
    let openURL: @MainActor (URL) -> Void

    @MainActor
    static var live: Self {
        Self(
            accessibilityGranted: AXIsProcessTrusted,
            accessibilityLimited: { OmniSpaceControlledApps.live.isLimited },
            requestAccessibility: {
                let options: NSDictionary = [axTrustedCheckOptionPrompt as NSString: true]
                _ = AXIsProcessTrustedWithOptions(options)
            },
            inputMonitoringGranted: HotkeyCenter.inputMonitoringAccessGranted,
            requestInputMonitoring: { _ = HotkeyCenter.requestInputMonitoringAccess() },
            screenRecordingGranted: { ScreenCapturePermissionMonitor.shared.refresh() },
            requestScreenRecording: { _ = CGRequestScreenCaptureAccess() },
            openURL: { NSWorkspace.shared.open($0) }
        )
    }

    @MainActor
    func snapshot() -> LaunchPermissionSnapshot {
        LaunchPermissionSnapshot(
            accessibilityGranted: accessibilityGranted(),
            accessibilityLimited: accessibilityLimited(),
            inputMonitoringGranted: inputMonitoringGranted(),
            screenRecordingGranted: screenRecordingGranted()
        )
    }
}

@MainActor @Observable
final class LaunchPermissionsModel {
    private(set) var snapshot: LaunchPermissionSnapshot
    var screenRecordingDeclined: Bool
    @ObservationIgnored private let environment: LaunchPermissionEnvironment
    @ObservationIgnored private let runtimeState: RuntimeStateStore

    init(environment: LaunchPermissionEnvironment = .live, runtimeState: RuntimeStateStore) {
        self.environment = environment
        self.runtimeState = runtimeState
        screenRecordingDeclined = runtimeState.screenRecordingPromptDeclined
        snapshot = environment.snapshot()
    }

    var needsPrompt: Bool {
        snapshot.needsPrompt(screenRecordingDeclined: runtimeState.screenRecordingPromptDeclined)
    }

    var primaryActionTitle: String {
        snapshot.screenRecordingGranted
            ? "Start OmniSpaceWM"
            : "Continue Without Screen Recording"
    }

    func refresh() {
        snapshot = environment.snapshot()
    }

    func request(_ kind: LaunchPermissionKind) {
        switch kind {
        case .accessibility: environment.requestAccessibility()
        case .inputMonitoring: environment.requestInputMonitoring()
        case .screenRecording: environment.requestScreenRecording()
        }
        refresh()
    }

    var controlList: OmniSpaceControlList {
        environment.controlList
    }

    func openSettings(for kind: LaunchPermissionKind) {
        guard let url = kind.settingsURL else { return }
        environment.openURL(url)
    }

    func openDataPage() {
        environment.openURL(OmniSpacePermissionTexts.dataPage)
    }

    func confirmStart() -> Bool {
        refresh()
        guard snapshot.requiredGranted else { return false }
        runtimeState.screenRecordingPromptDeclined = screenRecordingDeclined
        return true
    }
}

@MainActor
final class LaunchPermissionsWindowController {
    private let presenter: HostedWindowPresenter
    private let model: LaunchPermissionsModel
    private var startAction: (@MainActor () -> Void)?
    private var quitAction: (@MainActor () -> Void)?

    init(
        environment: LaunchPermissionEnvironment = .live,
        ownedWindowRegistry: OwnedWindowRegistry = .shared,
        runtimeState: RuntimeStateStore
    ) {
        presenter = HostedWindowPresenter(ownedWindowRegistry: ownedWindowRegistry)
        model = LaunchPermissionsModel(environment: environment, runtimeState: runtimeState)
    }

    var needsPrompt: Bool {
        model.needsPrompt
    }

    func show(
        onStart: @escaping @MainActor () -> Void,
        onQuit: @escaping @MainActor () -> Void
    ) {
        startAction = onStart
        quitAction = onQuit
        model.refresh()
        presenter.present(
            title: "OmniSpaceWM Permissions",
            styleMask: [.titled, .resizable],
            contentSize: LaunchPermissionsView.normalSize,
            minSize: LaunchPermissionsView.minimumSize,
            configure: { window in
                window.collectionBehavior = [.moveToActiveSpace]
            },
            onWillClose: { [weak self] in
                self?.clearActions()
            },
            content: {
                LaunchPermissionsView(
                    model: model,
                    onStart: { [weak self] in self?.start() },
                    onQuit: { [weak self] in self?.quit() }
                )
            }
        )
    }

    private func start() {
        guard let startAction, model.confirmStart() else { return }
        clearActions()
        presenter.close()
        startAction()
    }

    private func quit() {
        guard let quitAction else { return }
        clearActions()
        presenter.close()
        quitAction()
    }

    private func clearActions() {
        startAction = nil
        quitAction = nil
    }
}

struct LaunchPermissionsView: View {
    static let normalSize = NSSize(width: 720, height: 700)
    static let minimumSize = NSSize(width: 720, height: 500)

    @Bindable var model: LaunchPermissionsModel
    let onStart: @MainActor () -> Void
    let onQuit: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Label("OmniSpaceWM Permissions", systemImage: "checkmark.shield")
                    .font(.title2.bold())
                    .accessibilityHeading(.h1)
                Text(OmniSpacePermissionTexts.introduction)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            Divider()

            ScrollView {
                LaunchPermissionsContent(model: model)
            }

            Divider()

            HStack(spacing: 12) {
                Button("Quit OmniSpaceWM", action: onQuit)
                Spacer()
                Button("Check Again", action: model.refresh)
                Button(model.primaryActionTitle, action: onStart)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.snapshot.requiredGranted)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .background(.background)
        .onAppear(perform: model.refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }
}
