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
        let homeless: WorkspaceDescriptor.ID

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
        openIntake(of: controller, focusing: token)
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

    func testFocusInAWorkspaceWithoutAKnownDisplayOpensItOnTheDisplayInUse() throws {
        for start in 0 ..< 4 {
            let desk = try makeDesk(4)
            let controller = desk.controller
            defer {
                controller.eventIntake.close()
                controller.deadlineWheel.stop()
            }
            let manager = desk.manager
            let token = addWindow(100, to: desk.homeless, pid: 990_300, manager: manager)
            XCTAssertNil(manager.homeMonitorId(for: desk.homeless))
            XCTAssertNil(manager.descriptor(for: desk.homeless)?.assignedMonitorPoint)
            openIntake(of: controller, focusing: token)
            controller.mouseWarpHandler.notePointerEdgeCrossing(to: desk.displays[start].id)
            let before = manager.activeVisibleWorkspaceMap()

            XCTAssertTrue(EventIntake.post(.axWindow(.focusedWindowChanged(
                pid: token.pid,
                callbackGeneration: nil
            ))))
            controller.eventIntake.drainNow()
            controller.eventIntake.drainNow()

            XCTAssertEqual(manager.selectedManagedToken, token)
            XCTAssertEqual(manager.interactionMonitorId, desk.displays[start].id)
            var expected = before
            expected[desk.displays[start].id] = desk.homeless
            XCTAssertEqual(manager.activeVisibleWorkspaceMap(), expected)
            assertNextCommandActs(on: start, of: desk, context: "start \(start)")
        }
    }

    func testAWorkspaceWithoutAConnectedHomePrefersItsSavedPositionAndReportsItsMoveOnce() throws {
        for isSaved in [false, true] {
            let desk = try makeDesk(4)
            defer { desk.controller.deadlineWheel.stop() }
            let manager = desk.manager
            let token = addWindow(100, to: desk.homeless, manager: manager)
            if isSaved {
                manager.updateWorkspace(desk.homeless) {
                    $0.assignedMonitorPoint = desk.displays[1].workspaceAnchorPoint
                }
            }
            _ = manager.setInteractionMonitor(desk.displays[2].id)
            let target = desk.displays[isSaved ? 1 : 2]
            var moves: [ConfigScriptEventPayload] = []
            let observers = ConfigScriptEventObservers(
                controller: desk.controller, kinds: [.workspaceMoveToMonitor]
            ) { moves.append($1) }
            defer { observers.stop() }

            XCTAssertTrue(manager.confirmManagedFocus(
                token, in: desk.homeless, activateWorkspaceOnMonitor: true
            ))
            XCTAssertEqual(manager.monitorIdShowingWorkspace(desk.homeless), target.id)
            XCTAssertEqual(manager.interactionMonitorId, target.id)
            let first = desk.displays[0]
            XCTAssertEqual(moves, isSaved ? [] : [
                .init(id: desk.homeless.uuidString, name: "9", edge: .monitor(
                    id: target.id.scriptIdentifier, name: target.name,
                    previousId: first.id.scriptIdentifier, previousName: first.name
                ))
            ])
        }
    }

    func testAFullscreenWindowInAWorkspaceWithoutAKnownDisplayKeepsTheDisplayInUse() throws {
        for start in 0 ..< 4 {
            let desk = try makeDesk(4)
            defer { desk.controller.deadlineWheel.stop() }
            let manager = desk.manager
            let token = addWindow(100, to: desk.homeless, manager: manager)
            _ = manager.setInteractionMonitor(desk.displays[start].id)
            XCTAssertTrue(manager.markNativeFullscreenSuspended(token, ownsNativeFocus: false))
            let entry = try XCTUnwrap(manager.entry(for: token))
            XCTAssertTrue(desk.controller.selectNativeFullscreenPlaceholder(entry))
            XCTAssertEqual(manager.selectedManagedToken, token)
            XCTAssertEqual(manager.interactionMonitorId, desk.displays[start].id)
        }
    }

    func testCloseAndFocusNotificationsKeepTheDisplayInUse() async throws {
        for index in 0 ..< 4 {
            for other in [0, 3] where other != index {
                for order in CloseOrder.allCases {
                    let desk = try makeDesk(4, opensWindows: false)
                    let controller = desk.controller
                    let handler = controller.axEventHandler
                    defer {
                        handler.resetManagedReplacementState()
                        controller.eventIntake.close()
                        controller.deadlineWheel.stop()
                    }
                    let manager = desk.manager
                    controller.niriLayoutHandler.enableNiriLayout()
                    await WindowAdmissionTestSupport.drainLayoutRefreshes(controller)
                    let engine = try XCTUnwrap(controller.niriEngine)
                    let shown = desk.shown[index]
                    let prior = addWindow(400, to: shown, pid: 990_400, manager: manager)
                    let sibling = addWindow(401, to: desk.shown[other], pid: 990_401, manager: manager)
                    let popup = WindowToken(pid: sibling.pid, windowId: 990_602)
                    manager.addWindow(
                        WindowAdmissionTestSupport.axRef(for: popup), pid: popup.pid, windowId: popup.windowId,
                        to: shown, mode: .floating, managedReplacementMetadata: popupMetadata(in: shown)
                    )
                    let priorNode = engine.addWindow(token: prior, to: shown, afterSelection: nil)
                    _ = engine.addWindow(token: sibling, to: desk.shown[other], afterSelection: nil)
                    manager.commitWorkspaceSelection(nodeId: priorNode.id, focusedToken: prior, in: shown)
                    XCTAssertTrue(manager.setManagedFocus(prior, in: shown))
                    XCTAssertTrue(manager.setManagedFocus(popup, in: shown))
                    openIntake(of: controller, focusing: sibling)

                    let close = { EventIntake.post(.cgs(.closed(windowId: UInt32(popup.windowId)))) }
                    let focus = {
                        EventIntake.post(.axWindow(.focusedWindowChanged(pid: sibling.pid, callbackGeneration: nil)))
                    }
                    let context = "display \(index), sibling on \(other), \(order)"
                    switch order {
                    case .closeThenFocus:
                        XCTAssertTrue(close())
                        XCTAssertTrue(focus())
                    case .focusThenClose:
                        XCTAssertTrue(focus())
                        XCTAssertTrue(close())
                    case .focusDuringReplacementHold:
                        XCTAssertTrue(close())
                        controller.eventIntake.drainNow()
                        await handler.lifecycleQueries.task?.value
                        XCTAssertTrue(handler.hasPendingManagedReplacementDestroy(popup), context)
                        XCTAssertTrue(focus())
                    }
                    controller.eventIntake.drainNow()
                    controller.eventIntake.drainNow()
                    if order == .focusDuringReplacementHold {
                        XCTAssertTrue(handler.hasPendingManagedReplacementDestroy(popup), context)
                    }
                    await handler.lifecycleQueries.task?.value
                    await handler.awaitPendingManagedReplacementBursts(for: [popup.pid])
                    await WindowAdmissionTestSupport.drainLayoutRefreshes(controller)

                    XCTAssertNil(manager.entry(for: popup), context)
                    XCTAssertEqual(manager.interactionMonitorId, desk.displays[index].id, context)
                    assertNextCommandActs(on: index, of: desk, context: context)
                }
            }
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

    private enum CloseOrder: CaseIterable {
        case closeThenFocus, focusThenClose, focusDuringReplacementHold
    }

    private func popupMetadata(in workspace: WorkspaceDescriptor.ID) -> ManagedReplacementMetadata {
        ManagedReplacementMetadata(
            bundleId: "com.omniwm.tests.popup", workspaceId: workspace, mode: .floating,
            role: kAXWindowRole as String, subrole: kAXStandardWindowSubrole as String,
            title: "popup", windowLevel: 0, parentWindowId: nil,
            frame: CGRect(x: 100, y: 100, width: 600, height: 400)
        )
    }

    private func openIntake(of controller: WMController, focusing token: WindowToken) {
        let fact = FocusedWindowFact(
            axRef: WindowAdmissionTestSupport.axRef(for: token), isFullscreen: false, isSystemModalSurface: false
        )
        controller.axEventHandler.windowInfoProvider = { _ in nil }
        controller.factResolver.factProvider = { $0 == token.pid ? fact : nil }
        controller.hasStartedServices = true
        controller.eventIntake.open(sink: controller.eventInterpreter)
    }

    private func assertNextCommandActs(on index: Int, of desk: Desk, context: String) {
        let before = desk.manager.activeVisibleWorkspaceMap()
        desk.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)
        let after = desk.manager.activeVisibleWorkspaceMap()
        for (position, display) in desk.displays.enumerated() {
            if position == index {
                XCTAssertNotEqual(after[display.id], before[display.id], context)
            } else {
                XCTAssertEqual(after[display.id], before[display.id], context)
            }
        }
    }

    private func focus(
        _ token: WindowToken, in workspace: WorkspaceDescriptor.ID, on manager: WorkspaceManager, confirms: Bool
    ) -> Bool {
        confirms
            ? manager.confirmManagedFocus(token, in: workspace, activateWorkspaceOnMonitor: false)
            : manager.setManagedFocus(token, in: workspace)
    }

    private func makeDesk(_ count: Int, opensWindows: Bool = true) throws -> Desk {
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
        } + [WorkspaceConfiguration(
            name: "9",
            monitorAssignment: .specificDisplay(OutputId(displayId: 980_099, name: "Disconnected")),
            layoutType: .niri
        )]
        let manager = controller.workspaceManager
        manager.applyMonitorConfigurationChange(displays)
        manager.applySettings()
        let shown = try displays.indices.map { try XCTUnwrap(manager.workspaceId(named: String($0 + 1))) }
        let hidden = try displays.indices.map { try XCTUnwrap(manager.workspaceId(named: String($0 + 5))) }
        for index in displays.indices {
            XCTAssertTrue(manager.setActiveWorkspace(shown[index], on: displays[index].id))
        }
        let windows = opensWindows
            ? displays.indices.map { addWindow($0 + 1, to: shown[$0], manager: manager) } : []
        return try Desk(
            controller: controller, displays: displays, shown: shown, hidden: hidden, windows: windows,
            homeless: XCTUnwrap(manager.workspaceId(named: "9"))
        )
    }

    private func addWindow(
        _ id: Int, to workspace: WorkspaceDescriptor.ID, mode: TrackedWindowMode = .tiling, pid: pid_t = 990_100,
        manager: WorkspaceManager
    ) -> WindowToken {
        let token = WindowToken(pid: pid, windowId: 990_200 + id)
        return manager.addWindow(
            WindowAdmissionTestSupport.axRef(for: token), pid: token.pid, windowId: token.windowId,
            to: workspace, mode: mode
        )
    }
}
