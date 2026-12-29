// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

@MainActor
enum DiagnosticsIssueAggregator {
    static func applicableIssues(
        controller: WMController,
        systemHotkeyQuery: HotkeyAdvisoryDetector.SystemHotkeyQuery = HotkeyAdvisoryDetector.liveSystemHotkeyQuery,
        controlledApps: OmniSpaceControlledApps = .live
    ) -> [DiagnosticsIssue] {
        var issues: [DiagnosticsIssue] = []

        if !controller.accessibilityPermissionGranted {
            issues.append(DiagnosticsIssue(kind: .accessibilityNotGranted))
        }
        let appsWithoutPermission = controlledApps.appsWithoutPermission()
        if !appsWithoutPermission.isEmpty {
            issues.append(DiagnosticsIssue(kind: .accessibilityLimited(apps: appsWithoutPermission)))
        }
        if let issue = controller.inputTapIssue {
            issues.append(issue)
        }

        let hotkeyIssues = controller.hotkeyRegistrationFailures
            .filter { $0.value != .eventTapUnavailable }
            .sorted { $0.key.displayName < $1.key.displayName }
            .map { failure in
                DiagnosticsIssue(kind: .hotkeyRegistration(command: failure.key.displayName, reason: failure.value))
            }
        issues.append(contentsOf: hotkeyIssues)

        issues.append(contentsOf: HotkeyAdvisoryDetector.issues(
            currentBindings: controller.settings.hotkeyBindings,
            defaults: HotkeyBindingRegistry.defaults(),
            systemHotkeyQuery: systemHotkeyQuery
        ))

        issues.append(contentsOf: SidedHyperBindingDetector.issues(
            currentBindings: controller.settings.hotkeyBindings
        ))

        issues.append(contentsOf: DisplayEnvironmentDiagnostics.issues(
            monitors: Monitor.current(),
            spacesMode: controller.displaySpacesMode
        ))

        issues.append(contentsOf: SettingsConfigDiagnostics.issues(
            directoryURL: controller.settings.settingsFileURL.deletingLastPathComponent(),
            notice: controller.settings.configNotice,
            tomlImport: controller.settings.tomlImportNotice,
            scriptLoadError: controller.settings.configScriptLoadError
        ))

        if let recipes = controller.configScript?.recipeAttention {
            issues.append(DiagnosticsIssue(kind: recipes))
        }

        return issues
    }
}
