// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@preconcurrency import ApplicationServices
import Foundation

enum OmniSpaceControlList: CaseIterable {
    case accessibility
    case deviceControl
    case protectionOverride

    static let current = list(for: ProcessInfo.processInfo.operatingSystemVersion)

    static func list(for version: OperatingSystemVersion) -> Self {
        switch (version.majorVersion, version.minorVersion) {
        case (...26, _): .accessibility
        case (27, ..<3): .deviceControl
        default: .protectionOverride
        }
    }

    var name: String {
        switch self {
        case .accessibility: "Accessibility"
        case .deviceControl: "Device Control and Data Access"
        case .protectionOverride: "System & App Protection Override"
        }
    }

    var offersChoiceOfApps: Bool {
        self == .protectionOverride
    }
}

struct OmniSpaceControlledApps {
    struct App: Equatable {
        let name: String
        let bundleID: String
    }

    let isTrusted: @MainActor () -> Bool
    let controlsAllApps: @MainActor () -> Bool
    let mayControl: @MainActor (String) -> Bool
    let runningApps: @MainActor () -> [App]

    @MainActor
    static var live: Self {
        Self(
            isTrusted: AXIsProcessTrusted,
            controlsAllApps: {
                guard #available(macOS 27.3, *) else { return true }
                return isAllowed(kAXTrustedCheckTargetAllApplications)
            },
            mayControl: { bundleID in
                guard #available(macOS 27.3, *) else { return true }
                return isAllowed(bundleID as CFString)
            },
            runningApps: {
                let pidsWithWindows = AXManager.fullRescanDiscoveryEvidence().pidsWithWindows
                return NSWorkspace.shared.runningApplications.compactMap { app in
                    let hasWindow = pidsWithWindows.contains(app.processIdentifier)
                    guard isEligible(app.activationPolicy, hasWindow: hasWindow),
                          AXManager.shouldTrack(app, pid: app.processIdentifier),
                          let bundleID = app.bundleIdentifier
                    else { return nil }
                    return App(name: app.localizedName ?? bundleID, bundleID: bundleID)
                }
            }
        )
    }

    @available(macOS 27.3, *)
    private static func isAllowed(_ target: CFString) -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier: target] as CFDictionary)
    }

    static func isEligible(_ policy: NSApplication.ActivationPolicy, hasWindow: Bool) -> Bool {
        AXWindowInspectionContext.fullRescanEnumerationRoute(
            activationPolicy: policy, hasDiscoveryEvidence: hasWindow, hasContext: false, hasPreservedState: false
        ) != nil
    }

    @MainActor
    func excludes(_ bundleID: String) -> Bool {
        !isTrusted() || !mayControl(bundleID)
    }

    @MainActor
    var isLimited: Bool {
        isTrusted() && !controlsAllApps()
    }

    @MainActor
    func appsWithoutPermission() -> [String] {
        guard isLimited else { return [] }
        return Set(runningApps().filter { !mayControl($0.bundleID) }.map(\.name))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

extension WMController {
    // Moves windows through the window server, which needs no permission to control their app.
    typealias WindowMover = ([SkyLightPositionTarget]) -> SkyLight.TransactionSubmissionResult

    static let moveWindowsWithoutPermission: WindowMover = {
        SkyLight.shared.batchMoveWindows(AXManager.windowServerPositions($0))
    }

    func releaseWindowsWithoutPermission(
        _ apps: OmniSpaceControlledApps = .live, bundleID: ((pid_t) -> String?)? = nil,
        move: WindowMover = WMController.moveWindowsWithoutPermission
    ) {
        guard apps.isLimited else { return }
        let bundleID = bundleID ?? appInfoCache.bundleId(for:)
        let entries = workspaceManager.allEntries().filter { $0.target.hostedMetadata == nil }
        let excluded = Dictionary(grouping: entries, by: \.pid).filter { pid, _ in
            bundleID(pid).map(apps.excludes) ?? false
        }
        guard !excluded.isEmpty else { return }
        returnParkedWindows(of: Set(excluded.keys), move: move)
        for window in excluded.values.joined() {
            if window.target == .steamUpdater {
                layoutRefreshController.retireSteamUpdaterWindow()
            } else if workspaceManager.hiddenState(for: window.token) == nil {
                axEventHandler.retireManagedWindowAfterDecisionRejection(window)
            }
        }
    }

    // Without the permission a parked window could never come back, so it returns when the permission is lost.
    func returnParkedWindows(
        of pids: Set<pid_t>? = nil, move: WindowMover = WMController.moveWindowsWithoutPermission
    ) {
        var positions: [SkyLightPositionTarget] = []
        var outcomes: [StopWindowOutcome] = []
        for target in serviceLifecycleManager.stopWindowTargets(includingOffscreenWindowsOfOthers: false)
            where pids?.contains(target.token.pid) ?? true
        {
            guard let current = layoutRefreshController.fastFrame(for: target.token, axRef: target.window),
                  let frame = target.destination(for: current)
            else { continue }
            positions.append(SkyLightPositionTarget(token: target.token, frame: frame))
            outcomes.append(StopWindowOutcome(target: target, frame: frame))
        }
        guard !positions.isEmpty, move(positions) != .unavailable else { return }
        outcomes.forEach(serviceLifecycleManager.reconcileStopOutcome)
    }
}
