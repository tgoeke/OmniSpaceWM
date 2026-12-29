// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class OmniSpaceDisplayInUseTests: XCTestCase {
    private struct Desk {
        let controller: WMController
        let displays: [Monitor]
        let shown: [WorkspaceDescriptor.ID]
        let hidden: [WorkspaceDescriptor.ID]
        let windows: [WindowToken]

        @MainActor var manager: WorkspaceManager {
            controller.workspaceManager
        }
    }

    private enum FocusOwner: CaseIterable {
        case managed, external, ownedSurface
    }

    func testFocusWithoutADisplayUsesTheOneShowingItsWorkspace() throws {
        for count in 1 ... 4 {
            for target in 0 ..< count {
                for start in 0 ..< count {
                    for confirms in [false, true] {
                        let desk = try makeDesk(count)
                        defer { desk.controller.deadlineWheel.stop() }
                        let manager = desk.manager
                        _ = manager.setInteractionMonitor(desk.displays[start].id)
                        XCTAssertTrue(focus(
                            desk.windows[target],
                            in: desk.shown[target],
                            on: manager,
                            confirms: confirms
                        ))

                        let context = "\(count) displays, \(start) to \(target), confirms \(confirms)"
                        XCTAssertEqual(manager.interactionMonitorId, desk.displays[target].id, context)
                        if start != target {
                            XCTAssertEqual(manager.previousInteractionMonitorId, desk.displays[start].id, context)
                        }
                        XCTAssertEqual(desk.controller.activeWorkspace()?.id, desk.shown[target], context)
                    }
                }
            }
        }
    }

    func testFocusInAWorkspaceNoDisplayShowsKeepsTheDisplayInUse() throws {
        for start in 0 ..< 4 {
            for confirms in [false, true] {
                let desk = try makeDesk(4)
                defer { desk.controller.deadlineWheel.stop() }
                let manager = desk.manager
                let hidden = desk.hidden[(start + 1) % 4]
                let token = addWindow(100, to: hidden, manager: manager)
                _ = manager.setInteractionMonitor(desk.displays[start].id)
                XCTAssertTrue(focus(token, in: hidden, on: manager, confirms: confirms))
                XCTAssertEqual(manager.selectedManagedToken, token)
                XCTAssertEqual(manager.interactionMonitorId, desk.displays[start].id)
            }
        }
    }

    func testObservedFocusDuringAMoveKeepsTheDisplayInUseUntilTheWorkspaceIsShown() throws {
        let desk = try makeDesk(4)
        let controller = desk.controller
        defer {
            controller.eventIntake.close()
            controller.deadlineWheel.stop()
        }
        let manager = desk.manager
        let token = addWindow(100, to: desk.hidden[1], manager: manager)
        let fact = FocusedWindowFact(
            axRef: WindowAdmissionTestSupport.axRef(for: token), isFullscreen: false, isSystemModalSurface: false
        )
        controller.axEventHandler.windowInfoProvider = { _ in nil }
        controller.factResolver.factProvider = { $0 == token.pid ? fact : nil }
        controller.hasStartedServices = true
        controller.eventIntake.open(sink: controller.eventInterpreter)
        XCTAssertTrue(manager.setInteractionMonitor(desk.displays[2].id))

        controller.isTransferringWindow = true
        XCTAssertTrue(controller.axEventHandler.handleAppActivation(pid: token.pid, source: .focusedWindowChanged))
        controller.eventIntake.drainNow()
        XCTAssertEqual(manager.selectedManagedToken, token)
        XCTAssertEqual(manager.interactionMonitorId, desk.displays[2].id)

        controller.isTransferringWindow = false
        XCTAssertTrue(controller.axEventHandler.handleAppActivation(pid: token.pid, source: .focusedWindowChanged))
        controller.eventIntake.drainNow()
        XCTAssertEqual(manager.monitorIdShowingWorkspace(desk.hidden[1]), desk.displays[1].id)
        XCTAssertEqual(manager.interactionMonitorId, desk.displays[1].id)
    }

    func testAShortcutAfterADisplayDisappearsActsOnTheFocusedWindow() throws {
        for owner in FocusOwner.allCases {
            for lost in 0 ..< 4 {
                for focused in 0 ..< 4 where focused != lost {
                    for crossesLate in [false, true] {
                        let desk = try makeDesk(4)
                        defer { desk.controller.deadlineWheel.stop() }
                        let manager = desk.manager
                        XCTAssertTrue(manager.setManagedFocus(desk.windows[focused], in: desk.shown[focused]))
                        switch owner {
                        case .managed: break
                        case .external: XCTAssertTrue(manager.recordExternalFocus(pid: 990_001, windowId: 1))
                        case .ownedSurface: XCTAssertTrue(manager.recordOwnedSurfaceFocus())
                        }

                        if !crossesLate {
                            desk.controller.mouseWarpHandler.notePointerEdgeCrossing(to: desk.displays[lost].id)
                        }
                        var remaining = desk.displays
                        remaining.remove(at: lost)
                        manager.applyMonitorConfigurationChange(remaining)
                        if crossesLate {
                            desk.controller.mouseWarpHandler.notePointerEdgeCrossing(to: desk.displays[lost].id)
                        }

                        let context = "\(owner), lost \(lost), focused \(focused), late \(crossesLate)"
                        let shows = desk.displays[focused].id
                        XCTAssertEqual(manager.interactionMonitorId, shows, context)
                        let before = manager.activeVisibleWorkspaceMap()
                        desk.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)
                        let after = manager.activeVisibleWorkspaceMap()
                        XCTAssertNotEqual(after[shows], before[shows], context)
                        for display in remaining where display.id != shows {
                            XCTAssertEqual(after[display.id], before[display.id], context)
                        }
                    }
                }
            }
        }
    }

    func testLosingTheDisplayOfTheFocusedWindowFollowsItsWorkspace() throws {
        for owner in FocusOwner.allCases {
            for lost in 0 ..< 4 {
                let desk = try makeDesk(4)
                defer { desk.controller.deadlineWheel.stop() }
                let manager = desk.manager
                XCTAssertTrue(manager.setManagedFocus(desk.windows[lost], in: desk.shown[lost]))
                switch owner {
                case .managed: break
                case .external: XCTAssertTrue(manager.recordExternalFocus(pid: 990_001, windowId: 1))
                case .ownedSurface: XCTAssertTrue(manager.recordOwnedSurfaceFocus())
                }
                var remaining = desk.displays
                remaining.remove(at: lost)
                manager.applyMonitorConfigurationChange(remaining)
                let context = "\(owner), lost \(lost)"
                let shows = try XCTUnwrap(manager.monitorIdShowingWorkspace(desk.shown[lost]), context)
                XCTAssertEqual(manager.interactionMonitorId, shows, context)
            }
        }
    }

    func testClosingAFloatingWindowKeepsTheDisplayInUse() throws {
        for index in 0 ..< 4 {
            let desk = try makeDesk(4)
            defer { desk.controller.deadlineWheel.stop() }
            let manager = desk.manager
            let popup = addWindow(200, to: desk.shown[index], mode: .floating, manager: manager)
            XCTAssertTrue(manager.setManagedFocus(desk.windows[index], in: desk.shown[index]))
            XCTAssertTrue(manager.setManagedFocus(popup, in: desk.shown[index]))
            XCTAssertEqual(manager.interactionMonitorId, desk.displays[index].id)

            XCTAssertNotNil(manager.removeWindow(pid: popup.pid, windowId: popup.windowId))
            XCTAssertEqual(manager.interactionMonitorId, desk.displays[index].id)
            XCTAssertTrue(manager.setManagedFocus(desk.windows[index], in: desk.shown[index]))
            XCTAssertEqual(manager.interactionMonitorId, desk.displays[index].id)
        }
    }

    func testANewFocusedWindowUsesOnlyADisplayThatShowsItsWorkspace() throws {
        for start in 0 ..< 4 {
            for target in 0 ..< 4 {
                for isShown in [false, true] {
                    let desk = try makeDesk(4)
                    defer { desk.controller.deadlineWheel.stop() }
                    let manager = desk.manager
                    _ = manager.setInteractionMonitor(desk.displays[start].id)
                    let token = WindowToken(pid: 990_100, windowId: 990_500)
                    XCTAssertTrue(manager.recordExternalFocus(pid: token.pid, windowId: token.windowId))
                    _ = addWindow(300, to: isShown ? desk.shown[target] : desk.hidden[target], manager: manager)

                    let context = "\(start) to \(target), shown \(isShown)"
                    XCTAssertEqual(manager.nativeManagedFocusToken, token, context)
                    XCTAssertEqual(
                        manager.interactionMonitorId, desk.displays[isShown ? target : start].id, context
                    )
                }
            }
        }
    }

    func testReducerKeepsTheDisplayInUseWhenAConfirmationNamesNone() {
        let workspace = WorkspaceDescriptor.ID()
        let token = WindowToken(pid: 990_002, windowId: 2)
        let current = Monitor.ID(displayId: 980_002)
        let previous = Monitor.ID(displayId: 980_001)
        let plan = StateReducer.reduce(
            event: .managedFocusConfirmed(
                token: token, workspaceId: workspace, monitorId: nil, requestId: nil, source: .workspaceManager
            ),
            existingEntry: nil,
            currentSnapshot: ReconcileSnapshot(
                topologyProfile: TopologyProfile(monitors: []),
                focusSession: FocusSessionSnapshot(
                    interactionMonitorId: current, previousInteractionMonitorId: previous
                ),
                windows: []
            ),
            monitors: []
        )
        XCTAssertEqual(plan.focusSession?.selectedManagedToken, token)
        XCTAssertEqual(plan.focusSession?.interactionMonitorId, current)
        XCTAssertEqual(plan.focusSession?.previousInteractionMonitorId, previous)
    }

    private func focus(
        _ token: WindowToken, in workspace: WorkspaceDescriptor.ID, on manager: WorkspaceManager, confirms: Bool
    ) -> Bool {
        confirms
            ? manager.confirmManagedFocus(token, in: workspace, activateWorkspaceOnMonitor: false)
            : manager.setManagedFocus(token, in: workspace)
    }

    private func makeDesk(_ count: Int) throws -> Desk {
        let displays = (0 ..< count).map { index in
            let frame = CGRect(x: index * 1000, y: 0, width: 1000, height: 800)
            return Monitor(
                id: .init(displayId: CGDirectDisplayID(980_001 + index)),
                displayId: CGDirectDisplayID(980_001 + index),
                frame: frame, visibleFrame: frame, hasNotch: false, name: "Display \(index)"
            )
        }
        let controller = WindowAdmissionTestSupport.controller()
        controller.motionPolicy.animationsEnabled = false
        controller.settings.workspaces.configurations = displays.indices.flatMap { index in
            [index + 1, index + 5].map {
                WorkspaceConfiguration(
                    name: String($0), monitorAssignment: .specificDisplay(OutputId(from: displays[index])),
                    layoutType: .niri
                )
            }
        }
        let manager = controller.workspaceManager
        manager.applyMonitorConfigurationChange(displays)
        manager.applySettings()
        let shown = try displays.indices.map { try XCTUnwrap(manager.workspaceId(named: String($0 + 1))) }
        let hidden = try displays.indices.map { try XCTUnwrap(manager.workspaceId(named: String($0 + 5))) }
        for index in displays.indices {
            XCTAssertTrue(manager.setActiveWorkspace(shown[index], on: displays[index].id))
        }
        let windows = displays.indices.map { addWindow($0 + 1, to: shown[$0], manager: manager) }
        return Desk(controller: controller, displays: displays, shown: shown, hidden: hidden, windows: windows)
    }

    private func addWindow(
        _ id: Int, to workspace: WorkspaceDescriptor.ID, mode: TrackedWindowMode = .tiling, manager: WorkspaceManager
    ) -> WindowToken {
        let token = WindowToken(pid: 990_100, windowId: 990_200 + id)
        return manager.addWindow(
            WindowAdmissionTestSupport.axRef(for: token), pid: token.pid, windowId: token.windowId,
            to: workspace, mode: mode
        )
    }
}
