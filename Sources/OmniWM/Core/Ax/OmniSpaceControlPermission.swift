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
                NSWorkspace.shared.runningApplications.compactMap { app in
                    guard app.activationPolicy == .regular,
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
