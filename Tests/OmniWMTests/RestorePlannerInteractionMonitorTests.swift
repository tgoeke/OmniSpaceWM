// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class RestorePlannerInteractionMonitorTests: XCTestCase {
    func testMissingInteractionSelectsPrimaryAcrossOriginsAndInputOrders() {
        for origin in [CGPoint(x: 0, y: 1440), CGPoint(x: -3440, y: 0)] {
            let (primary, secondary) = monitors(secondaryOrigin: origin)
            for monitors in [[primary, secondary], [secondary, primary]] {
                let plan = plan(monitors: monitors)
                XCTAssertEqual(plan.interactionMonitorId, primary.id)
                XCTAssertNil(plan.previousInteractionMonitorId)
            }
        }
    }

    func testStaleInteractionSelectsPrimaryAndPreservesConnectedPrevious() {
        for origin in [CGPoint(x: 0, y: 1440), CGPoint(x: -3440, y: 0)] {
            let (primary, secondary) = monitors(secondaryOrigin: origin)
            let plan = plan(
                monitors: [secondary, primary],
                interactionMonitorId: Monitor.ID(displayId: primary.displayId &+ 2),
                previousInteractionMonitorId: secondary.id
            )

            XCTAssertEqual(plan.interactionMonitorId, primary.id)
            XCTAssertEqual(plan.previousInteractionMonitorId, secondary.id)
        }
    }

    func testConnectedInteractionPreservesValidPreviousAndClearsStalePrevious() {
        for stalePrevious in [false, true] {
            let (primary, secondary) = monitors(secondaryOrigin: CGPoint(x: 0, y: 1440))
            let previous = stalePrevious ? Monitor.ID(displayId: primary.displayId &+ 2) : primary.id
            let plan = plan(
                monitors: [primary, secondary],
                interactionMonitorId: secondary.id,
                previousInteractionMonitorId: previous
            )
            XCTAssertEqual(plan.interactionMonitorId, secondary.id)
            XCTAssertEqual(plan.previousInteractionMonitorId, stalePrevious ? nil : primary.id)
        }
    }

    func testAbsentPrimaryUsesGeometricOrderRegardlessOfInputOrder() {
        let primaryDisplayId = CGMainDisplayID()
        let lower = monitor(displayId: primaryDisplayId &+ 1, origin: .zero)
        let upper = monitor(displayId: primaryDisplayId &+ 2, origin: CGPoint(x: 0, y: 1440))

        for monitors in [[lower, upper], [upper, lower]] {
            XCTAssertEqual(plan(monitors: monitors).interactionMonitorId, upper.id)
        }
    }

    func testFocusedWindowSelectsTheDisplayShowingItsWorkspace() {
        let displays = (0 ..< 4).map { index in
            monitor(displayId: CGMainDisplayID() &+ UInt32(index), origin: CGPoint(x: (index - 2) * -3440, y: 0))
        }
        let workspaces = displays.map { _ in WorkspaceDescriptor.ID() }
        let visible = Dictionary(uniqueKeysWithValues: zip(displays.map(\.id), workspaces))
        for (display, workspace) in zip(displays, workspaces) {
            let missing = plan(monitors: displays, focusedWorkspace: workspace, visibleAssignments: visible)
            XCTAssertEqual(missing.interactionMonitorId, display.id)
            let stale = plan(
                monitors: displays, interactionMonitorId: Monitor.ID(displayId: CGMainDisplayID() &+ 9),
                focusedWorkspace: workspace, visibleAssignments: visible
            )
            XCTAssertEqual(stale.interactionMonitorId, display.id)
            let connected = plan(
                monitors: displays, interactionMonitorId: display.id,
                focusedWorkspace: WorkspaceDescriptor.ID(), visibleAssignments: visible
            )
            XCTAssertEqual(connected.interactionMonitorId, display.id)
        }
        let unseen = plan(monitors: displays, focusedWorkspace: WorkspaceDescriptor.ID(), visibleAssignments: visible)
        XCTAssertEqual(unseen.interactionMonitorId, displays[0].id)
        XCTAssertNotEqual(unseen.interactionMonitorId, Monitor.sortedByPosition(displays).first?.id)
    }

    func testALostDisplayInUseIsReplacedByTheMainDisplayBeforeTheLeftmost() {
        let (primary, secondary) = monitors(secondaryOrigin: CGPoint(x: -3440, y: 0))
        let lost = monitor(displayId: primary.displayId &+ 2, origin: CGPoint(x: 3440, y: 0))
        let workspace = WorkspaceDescriptor.ID()
        for visible in [[:], [secondary.id: workspace], [primary.id: workspace]] {
            for owner in [NativeFocusOwner.none, .ownedSurface] {
                let plan = MonitorTopologyRestorePlanner.plan(.init(
                    snapshot: ReconcileSnapshot(
                        topologyProfile: TopologyProfile(monitors: [primary, secondary, lost]),
                        focusSession: FocusSessionSnapshot(nativeFocusOwner: owner, interactionMonitorId: lost.id),
                        windows: []
                    ),
                    previousMonitors: [primary, secondary, lost], newMonitors: [secondary, primary],
                    visibleWorkspaceMap: visible, disconnectedVisibleWorkspaceCache: [:],
                    runtimeOverrideReconnectPreferences: [:],
                    interactionMonitorId: lost.id, previousInteractionMonitorId: nil,
                    workspaceExists: { $0 == workspace },
                    homeMonitorId: { _, _ in visible.keys.first }, effectiveMonitorId: { _, _ in visible.keys.first }
                ))
                XCTAssertEqual(plan.visibleAssignments, visible)
                XCTAssertEqual(plan.interactionMonitorId, primary.id)
            }
        }
    }

    private func plan(
        monitors: [Monitor],
        interactionMonitorId: Monitor.ID? = nil,
        previousInteractionMonitorId: Monitor.ID? = nil,
        focusedWorkspace: WorkspaceDescriptor.ID? = nil,
        visibleAssignments: [Monitor.ID: WorkspaceDescriptor.ID] = [:]
    ) -> RestorePlanner.EventPlan {
        let sessions = Dictionary(uniqueKeysWithValues: monitors.map {
            ($0.id, MonitorSession(visibleWorkspaceId: WorkspaceDescriptor.ID(), previousVisibleWorkspaceId: nil))
        })
        let token = WindowToken(pid: 1, windowId: 1)
        let windows = focusedWorkspace.map {
            [ReconcileWindowSnapshot(
                token: token, workspaceId: $0, mode: .tiling, lifecyclePhase: .tiled,
                observedState: .initial(workspaceId: $0, monitorId: nil),
                desiredState: .initial(workspaceId: $0, monitorId: nil, disposition: .tiling),
                restoreWorkspaceId: nil
            )]
        } ?? []
        return RestorePlanner().planEvent(
            .init(
                event: .visibleWorkspacesChanged(sessions: sessions, source: .workspaceManager),
                snapshot: ReconcileSnapshot(
                    topologyProfile: TopologyProfile(monitors: monitors),
                    focusSession: FocusSessionSnapshot(
                        nativeFocusOwner: focusedWorkspace == nil ? .none : .managed(token),
                        interactionMonitorId: interactionMonitorId,
                        previousInteractionMonitorId: previousInteractionMonitorId
                    ),
                    windows: windows
                ),
                monitors: monitors,
                visibleAssignments: visibleAssignments
            )
        )
    }

    private func monitors(secondaryOrigin: CGPoint) -> (Monitor, Monitor) {
        let primaryDisplayId = CGMainDisplayID()
        return (
            monitor(displayId: primaryDisplayId, origin: .zero),
            monitor(displayId: primaryDisplayId &+ 1, origin: secondaryOrigin)
        )
    }

    private func monitor(displayId: CGDirectDisplayID, origin: CGPoint) -> Monitor {
        let frame = CGRect(origin: origin, size: CGSize(width: 3440, height: 1440))
        return Monitor(
            id: Monitor.ID(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Display \(displayId)"
        )
    }
}
