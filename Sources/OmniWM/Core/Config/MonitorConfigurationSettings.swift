// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import OmniWMIPC

@MainActor @Observable
final class MonitorConfigurationSettings {
    private nonisolated static let defaults = SettingsExport.Routing.defaults()
    @ObservationIgnored var onChange: (() -> Void)?

    var routingMode = MonitorConfigurationSettings.defaults.mode {
        didSet { onChange?() }
    }

    var arrangements = MonitorConfigurationSettings.defaults.arrangements {
        didSet { onChange?() }
    }

    var ranking: [OutputId] = [] {
        didSet {
            let normalized = MonitorRanking.normalized(ranking)
            if normalized != ranking {
                ranking = normalized
                return
            }
            onChange?()
        }
    }

    var orientationOverrides: [MonitorOrientationSettings] = [] {
        didSet { onChange?() }
    }

    func export() -> SettingsExport.Routing {
        SettingsExport.Routing(
            mode: routingMode,
            arrangements: arrangements
        )
    }

    func orientationSettings(for monitor: Monitor) -> MonitorOrientationSettings? {
        MonitorSettingsStore.get(for: monitor, in: orientationOverrides)
    }

    func effectiveOrientation(for monitor: Monitor) -> Monitor.Orientation {
        if let override = orientationSettings(for: monitor),
           let orientation = override.orientation
        {
            return orientation
        }
        return monitor.autoOrientation
    }

    func updateOrientationSettings(_ settings: MonitorOrientationSettings, for monitor: Monitor) {
        MonitorSettingsStore.update(settings, for: monitor, in: &orientationOverrides)
    }

    func removeOrientationSettings(for monitor: Monitor) {
        MonitorSettingsStore.remove(for: monitor, from: &orientationOverrides)
    }

    func storeRoutingLayout(_ layout: [MonitorRoutingSettings], for monitors: [Monitor]) {
        MonitorRouting.store(layout, for: monitors, in: &arrangements)
    }
}

enum OmniSpaceMonitorSetupFinish: Equatable {
    case saved(workspacesChanged: Bool)
    case checkArrangement
    case checkWorkspaces
    case displaysChanged
    case notSaved
    case needsConfirmation
}

extension SettingsStore {
    func finishMonitorSetup(_ draft: inout MonitorSetupDraft, monitors: [Monitor]) -> OmniSpaceMonitorSetupFinish {
        readChangedSettingsFile()
        draft.adoptUntouched(
            mouseWarpEnabled: pointer.enabled,
            routing: self.monitors.export(),
            monitors: monitors
        )
        guard draft.readiness(for: monitors) != .disconnected else { return .checkArrangement }
        guard !draft.adoptSaved(
            ranking: self.monitors.ranking,
            workspaceConfigurations: workspaces.configurations
        ) else { return .checkWorkspaces }
        guard draft.readiness(for: monitors) == .ready else { return .displaysChanged }
        guard draft.hasWorkspaceCoverage(in: monitors) else { return .checkWorkspaces }
        let routingSettings = draft.routingSettingsToSave(monitors: monitors)
        let workspacesChanged = workspaces.configurations != draft.workspaceConfigurations
        saveTogether {
            applyMonitorSetup(
                routingSettings: routingSettings,
                monitors: monitors,
                mouseWarpEnabled: draft.mouseWarpEnabled,
                workspaceConfigurations: draft.workspaceConfigurations
            )
        }
        savePendingChanges()
        guard !needsFormulaConfirmation else { return .needsConfirmation }
        guard configNotice == nil,
              hasMonitorSetup(draft, routingSettings: routingSettings, monitors: monitors)
        else { return .notSaved }
        return .saved(workspacesChanged: workspacesChanged)
    }

    private func hasMonitorSetup(
        _ draft: MonitorSetupDraft,
        routingSettings: [MonitorRoutingSettings]?,
        monitors: [Monitor]
    ) -> Bool {
        if let routingSettings {
            let arrangements = self.monitors.arrangements
            guard self.monitors.routingMode == .custom,
                  let index = MonitorRouting.exactArrangementIndex(for: monitors, in: arrangements),
                  arrangements[index].monitors == routingSettings
            else { return false }
        }
        return pointer.enabled == draft.mouseWarpEnabled
            && workspaces.configurations == draft.workspaceConfigurations
    }

    func applyMonitorSetup(
        routingSettings: [MonitorRoutingSettings]?,
        monitors: [Monitor],
        mouseWarpEnabled: Bool,
        workspaceConfigurations: [WorkspaceConfiguration]
    ) {
        if let routingSettings {
            self.monitors.storeRoutingLayout(routingSettings, for: monitors)
            self.monitors.routingMode = .custom
        }
        self.pointer.enabled = mouseWarpEnabled
        if workspaces.configurations != workspaceConfigurations {
            workspaces.configurations = workspaceConfigurations
        }
    }
}
