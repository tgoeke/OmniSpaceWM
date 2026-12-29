// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Dispatch
import Foundation
import QuartzCore

extension WorkspaceManager {
    @discardableResult
    func setInteractionMonitor(_ monitorId: Monitor.ID?, preservePrevious: Bool = true) -> Bool {
        if let monitorId, !hasMonitor(monitorId) { return false }
        return updateInteractionMonitor(monitorId, preservePrevious: preservePrevious, notify: true)
    }

    @discardableResult
    func setManagedFocus(
        _ token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID,
        onMonitor monitorId: Monitor.ID? = nil,
        trace: FocusPipelineTrace.Activation? = nil
    ) -> Bool {
        let normalizedMonitorId = connectedMonitorId(monitorId) ?? monitorIdShowingWorkspace(workspaceId)
        guard canConfirmManagedFocus(token, in: workspaceId, requestId: nil) else {
            return false
        }
        var changed = rememberFocus(token, in: workspaceId)
        if let normalizedMonitorId {
            changed = updateInteractionMonitor(normalizedMonitorId, preservePrevious: true, notify: false) || changed
        }
        changed = applyManagedFocusConfirmation(
            token, workspaceId: workspaceId, monitorId: normalizedMonitorId, requestId: nil, trace: trace
        ) || changed
        if changed {
            notifySessionStateChanged()
        }
        drainPendingRuntimeMonitorOverrideClears()
        return changed
    }

    @discardableResult
    func confirmManagedFocus(
        _ token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID,
        onMonitor monitorId: Monitor.ID? = nil,
        activateWorkspaceOnMonitor: Bool,
        requestId: UInt64? = nil,
        trace: FocusPipelineTrace.Activation? = nil
    ) -> Bool {
        let givenMonitorId = connectedMonitorId(monitorId)
        guard canConfirmManagedFocus(token, in: workspaceId, requestId: requestId) else {
            return false
        }
        var changed = false

        if activateWorkspaceOnMonitor, givenMonitorId == nil {
            placeOnInteractionMonitorIfUnknown(workspaceId)
        }
        if activateWorkspaceOnMonitor,
           let monitor = givenMonitorId.flatMap(monitor(byId:)) ?? monitor(for: workspaceId)
        {
            changed = setActiveWorkspaceInternal(
                workspaceId,
                on: monitor.id,
                anchorPoint: monitor.workspaceAnchorPoint,
                updateInteractionMonitor: false,
                notify: false
            ) || changed
        }

        let normalizedMonitorId = givenMonitorId ?? monitorIdShowingWorkspace(workspaceId)
        if let normalizedMonitorId {
            changed = updateInteractionMonitor(normalizedMonitorId, preservePrevious: true, notify: false) || changed
        }

        changed = rememberFocus(token, in: workspaceId) || changed
        changed = applyManagedFocusConfirmation(
            token, workspaceId: workspaceId, monitorId: normalizedMonitorId, requestId: requestId, trace: trace
        ) || changed

        if changed {
            notifySessionStateChanged()
        }

        drainPendingRuntimeMonitorOverrideClears()
        return changed
    }

    private func connectedMonitorId(_ monitorId: Monitor.ID?) -> Monitor.ID? {
        monitorId.flatMap { hasMonitor($0) ? $0 : nil }
    }

    private func applyManagedFocusConfirmation(
        _ token: WindowToken,
        workspaceId: WorkspaceDescriptor.ID,
        monitorId: Monitor.ID?,
        requestId: UInt64?,
        trace: FocusPipelineTrace.Activation?
    ) -> Bool {
        let previous = trace == nil ? nil : nativeManagedFocusToken
        let changed = applyFocusReconcileEvent(
            .managedFocusConfirmed(
                token: token,
                workspaceId: workspaceId,
                monitorId: monitorId,
                requestId: requestId,
                source: .workspaceManager
            )
        )
        if let trace, previous != token, nativeManagedFocusToken == token {
            FocusPipelineTrace.record(.activationCommit(
                trace, token: token, requestId: requestId, timeNs: DispatchTime.now().uptimeNanoseconds
            ))
        }
        return changed
    }

    func canConfirmManagedFocus(
        _ token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID,
        requestId: UInt64?
    ) -> Bool {
        if let requestId {
            return pendingManagedFocusMatches(
                token: token,
                workspaceId: workspaceId,
                requestId: requestId
            )
        }
        let request = focusSessionSnapshot.pendingManagedFocus
        guard request != .empty else {
            return true
        }
        return request.requestId == nil
            && request.token == token
            && request.workspaceId == workspaceId
    }

    @discardableResult
    func cancelManagedFocusRequest(
        matching token: WindowToken? = nil,
        workspaceId: WorkspaceDescriptor.ID? = nil,
        requestId: UInt64?
    ) -> Bool {
        let changed = applyFocusReconcileEvent(
            .managedFocusCancelled(
                token: token,
                workspaceId: workspaceId,
                requestId: requestId,
                source: .workspaceManager
            )
        )

        if changed {
            notifySessionStateChanged()
        }

        drainPendingRuntimeMonitorOverrideClears()
        return changed
    }

    @discardableResult
    func cancelCurrentManagedFocusRequest(
        matching token: WindowToken? = nil,
        workspaceId: WorkspaceDescriptor.ID? = nil
    ) -> Bool {
        let request = focusSessionSnapshot.pendingManagedFocus
        let matchesToken = token.map { request.token == $0 } ?? true
        let matchesWorkspace = workspaceId.map { request.workspaceId == $0 } ?? true
        guard matchesToken, matchesWorkspace, request != .empty else {
            return false
        }
        return cancelManagedFocusRequest(
            matching: token,
            workspaceId: workspaceId,
            requestId: request.requestId
        )
    }

    @discardableResult
    func clearNativeFocusOwner() -> Bool {
        let changed = applyFocusReconcileEvent(
            .nativeFocusOwnerChanged(
                owner: .none,
                preservePendingManagedFocus: false,
                source: .workspaceManager
            )
        )
        if changed {
            notifySessionStateChanged(surfaceScope: .border)
        }
        return changed
    }
}
