// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class OmniSpaceMonitorSetupFinishTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/")

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniSpaceMonitorSetupFinishTests-\(UUID().uuidString)", isDirectory: true)
        let root = directory
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    }

    func testFinishSavesWhenNothingChangedMeanwhile() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        var draft = makeDraft(settings, displays)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))
        XCTAssertEqual(settings.monitors.routingMode, .custom)
        XCTAssertEqual(settings.monitors.arrangements.count, 1)
    }

    func testFinishSavesNothingWhenARankingChangeLeavesADisplayWithoutAWorkspace() throws {
        let displays = makeDisplays(4)
        let settings = try makeSettings(displays, homes: displays.prefix(3).map(home) + [.rank(4)])
        var draft = makeDraft(settings, displays)
        XCTAssertTrue(draft.hasWorkspaceCoverage(in: displays))

        let ranking = settings.monitors.ranking
        settings.monitors.ranking = [ranking[3], ranking[1], ranking[2], ranking[0]]

        assertRefused(settings, &draft, displays, uncovered: [displays[3]])
    }

    func testFinishSavesNothingWhenAWorkspaceChangeLeavesADisplayWithoutAWorkspace() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        var draft = makeDraft(settings, displays)

        settings.workspaces.configurations.removeLast()

        assertRefused(settings, &draft, displays, uncovered: [displays[2]])
    }

    func testFinishSavesNothingWhenTheFileChangedButWasNotReadYet() throws {
        let displays = makeDisplays(4)
        let edits: [(MonitorAssignment, (SettingsStore) -> Void)] = [
            (.rank(4), { $0.monitors.ranking.swapAt(0, 3) }),
            (home(displays[3]), { $0.workspaces.configurations.removeLast() })
        ]
        for (index, (lastHome, edit)) in edits.enumerated() {
            let folder = "file-\(index)"
            let settings = try makeSettings(
                displays, homes: displays.prefix(3).map(home) + [lastHome], folder: folder, deferSaves: true
            )
            var draft = makeDraft(settings, displays)
            let editor = openSettings(displays, folder: folder, deferSaves: false)
            edit(editor)
            let saved = try Data(contentsOf: editor.settingsFileURL)

            assertRefused(settings, &draft, displays, uncovered: [displays[3]])

            settings.flushNow()
            XCTAssertEqual(try Data(contentsOf: editor.settingsFileURL), saved)
        }
    }

    func testFinishKeepsOtherSettingsThatChangedInTheFile() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        var draft = makeDraft(settings, displays)
        let editor = openSettings(displays, folder: "config", deferSaves: false)
        editor.gaps.size = 31
        XCTAssertEqual(settings.gaps.size, 16)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))

        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(saved.gaps.size, 31)
        XCTAssertEqual(saved.monitors.routingMode, .custom)
        XCTAssertEqual(saved.monitors.arrangements.count, 1)
    }

    func testFinishIsRefusedWhenTheSettingsCannotBeSaved() throws {
        let displays = makeDisplays(3)
        let damages: [(URL) throws -> Void] = [
            { try FileManager.default.removeItem(at: $0) },
            { try Data("return {".utf8).write(to: $0) },
            { try FileManager.default.setAttributes(
                [.posixPermissions: 0o500], ofItemAtPath: $0.deletingLastPathComponent().path
            ) }
        ]
        for (index, damage) in damages.enumerated() {
            for deferSaves in [true, false] {
                let settings = try makeSettings(
                    displays, folder: "damage-\(index)-\(deferSaves)", deferSaves: deferSaves
                )
                let file = settings.settingsFileURL
                defer {
                    try? FileManager.default.setAttributes(
                        [.posixPermissions: 0o700], ofItemAtPath: file.deletingLastPathComponent().path
                    )
                }
                var draft = makeDraft(settings, displays)
                draft.mouseWarpEnabled.toggle()
                let before = settings.toExport()
                try damage(file)
                let damaged = try? Data(contentsOf: file)

                for _ in 1 ... 2 {
                    XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .notSaved)
                    XCTAssertEqual(settings.toExport(), before)
                    XCTAssertNotNil(settings.configNotice)
                    XCTAssertEqual(try? Data(contentsOf: file), damaged)
                }
            }
        }
    }

    func testFinishAgainWithoutChangesCountsAsSavedUnlessTheFileIsMissing() throws {
        let displays = makeDisplays(3)
        let first = try makeSettings(displays)
        var draft = makeDraft(first, displays)
        XCTAssertEqual(first.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))

        let settings = openSettings(displays, folder: "config", deferSaves: true)
        draft = makeDraft(settings, displays)
        for _ in 1 ... 2 {
            XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))
        }

        try FileManager.default.removeItem(at: settings.settingsFileURL)
        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .notSaved)
    }

    func testFinishSavesOnceTheFileIsRepaired() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays, deferSaves: true)
        var draft = makeDraft(settings, displays)
        let contents = try Data(contentsOf: settings.settingsFileURL)
        try Data("return {".utf8).write(to: settings.settingsFileURL)
        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .notSaved)

        try contents.write(to: settings.settingsFileURL)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))
        XCTAssertNil(settings.configNotice)
        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(saved.monitors.routingMode, .custom)
        XCTAssertEqual(saved.monitors.arrangements.count, 1)
    }

    func testFinishKeepsMouseWarpAndGridEditsInTheFileThatTheUserDidNotTouch() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        settings.monitors.storeRoutingLayout(MonitorRouting.seedLayout(from: displays), for: displays)
        settings.monitors.routingMode = .custom
        var draft = makeDraft(settings, displays)
        let editor = openSettings(displays, folder: "config", deferSaves: false)
        editor.pointer.enabled.toggle()
        let grid = verticalGrid(displays)
        editor.monitors.storeRoutingLayout(grid, for: displays)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))

        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(saved.pointer.enabled, editor.pointer.enabled)
        XCTAssertEqual(cells(saved), grid.map(cell))
    }

    func testFinishSavesWhatTheUserChangedOverEditsInTheFile() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        settings.monitors.storeRoutingLayout(MonitorRouting.seedLayout(from: displays), for: displays)
        settings.monitors.routingMode = .custom
        var draft = makeDraft(settings, displays)
        draft.mouseWarpEnabled.toggle()
        try draft.place(displays[2].id, at: XCTUnwrap(draft.cell(for: displays[1].id)))
        let chosen = try XCTUnwrap(draft.routingSettings(monitors: displays))
        let editor = openSettings(displays, folder: "config", deferSaves: false)
        editor.gaps.size = 31
        editor.monitors.storeRoutingLayout(verticalGrid(displays), for: displays)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))

        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertNotEqual(saved.pointer.enabled, editor.pointer.enabled)
        XCTAssertEqual(cells(saved), chosen.map(cell))
        XCTAssertEqual(saved.gaps.size, 31)
    }

    func testFinishSavesALaterChoiceThatMatchesTheOpeningValues() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        let opening = settings.pointer.enabled
        settings.monitors.storeRoutingLayout(MonitorRouting.seedLayout(from: displays), for: displays)
        settings.monitors.routingMode = .custom
        var draft = makeDraft(settings, displays)
        let openingCell = try XCTUnwrap(draft.cell(for: displays[2].id))
        let openingGrid = try XCTUnwrap(draft.routingSettings(monitors: displays))
        draft.mouseWarpEnabled = !opening
        try draft.place(displays[2].id, at: XCTUnwrap(draft.cell(for: displays[1].id)))
        draft.adoptUntouched(
            mouseWarpEnabled: !opening,
            routing: .init(mode: .custom, arrangements: [MonitorArrangement(monitors: verticalGrid(displays))]),
            monitors: displays
        )

        draft.mouseWarpEnabled = opening
        draft.place(displays[2].id, at: openingCell)
        let editor = openSettings(displays, folder: "config", deferSaves: false)
        editor.pointer.enabled = !opening
        editor.monitors.storeRoutingLayout(verticalGrid(displays), for: displays)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))

        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(saved.pointer.enabled, opening)
        XCTAssertEqual(cells(saved), openingGrid.map(cell))
    }

    func testAChoiceStaysWhenTheFileCatchesUpWithItAndThenChangesAgain() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        let opening = settings.pointer.enabled
        settings.monitors.storeRoutingLayout(MonitorRouting.seedLayout(from: displays), for: displays)
        settings.monitors.routingMode = .custom
        var draft = makeDraft(settings, displays)
        draft.mouseWarpEnabled = !opening
        try draft.place(displays[2].id, at: XCTUnwrap(draft.cell(for: displays[1].id)))
        let chosen = try XCTUnwrap(draft.routingSettings(monitors: displays))
        draft.adoptUntouched(
            mouseWarpEnabled: !opening,
            routing: .init(mode: .custom, arrangements: [MonitorArrangement(monitors: chosen)]),
            monitors: displays
        )
        let editor = openSettings(displays, folder: "config", deferSaves: false)
        editor.monitors.storeRoutingLayout(verticalGrid(displays), for: displays)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))

        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(saved.pointer.enabled, !opening)
        XCTAssertEqual(cells(saved), chosen.map(cell))
    }

    func testAChoiceStaysWhenTheUserReturnsToTheOpeningValuesBeforeTheFileChanges() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        let opening = settings.pointer.enabled
        settings.monitors.storeRoutingLayout(MonitorRouting.seedLayout(from: displays), for: displays)
        settings.monitors.routingMode = .custom
        var draft = makeDraft(settings, displays)
        let openingCell = try XCTUnwrap(draft.cell(for: displays[2].id))
        let openingGrid = try XCTUnwrap(draft.routingSettings(monitors: displays))
        draft.mouseWarpEnabled = !opening
        draft.mouseWarpEnabled = opening
        try draft.place(displays[2].id, at: XCTUnwrap(draft.cell(for: displays[1].id)))
        draft.place(displays[2].id, at: openingCell)
        let editor = openSettings(displays, folder: "config", deferSaves: false)
        editor.pointer.enabled = !opening
        editor.monitors.storeRoutingLayout(verticalGrid(displays), for: displays)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))

        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(saved.pointer.enabled, opening)
        XCTAssertEqual(cells(saved), openingGrid.map(cell))
    }

    func testFinishLeavesAnUntouchedGridAsItIsInTheFile() throws {
        let displays = makeDisplays(3)
        var gaps = verticalGrid(displays)
        gaps[1].gridRow = 3
        gaps[2].gridRow = 7
        let larger = verticalGrid(makeDisplays(4))
        let edits: [(MonitorConfigurationSettings) -> Void] = [
            { _ in },
            { $0.arrangements = [MonitorArrangement(monitors: gaps)] },
            { $0.arrangements = [MonitorArrangement(monitors: larger)] },
            { $0.arrangements = [] },
            { $0.routingMode = .macOS }
        ]
        for (index, edit) in edits.enumerated() {
            for openingGrid in [gaps, larger] {
                let folder = "grid-\(index)-\(openingGrid.count)"
                let settings = try makeSettings(displays, folder: folder)
                settings.monitors.arrangements = [MonitorArrangement(monitors: openingGrid)]
                settings.monitors.routingMode = .custom
                var draft = makeDraft(settings, displays)
                draft.mouseWarpEnabled.toggle()
                let editor = openSettings(displays, folder: folder, deferSaves: false)
                edit(editor.monitors)
                let edited = openSettings(displays, folder: folder, deferSaves: false).monitors.export()

                XCTAssertEqual(
                    settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false)
                )

                let saved = openSettings(displays, folder: folder, deferSaves: false)
                XCTAssertEqual(saved.monitors.export(), edited, folder)
                XCTAssertNotEqual(saved.pointer.enabled, editor.pointer.enabled)
            }
        }
    }

    func testFinishAsksForTheArrangementWhenTheGridInTheFileLeavesADisplayOut() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        settings.monitors.storeRoutingLayout(MonitorRouting.seedLayout(from: displays), for: displays)
        settings.monitors.routingMode = .custom
        var draft = makeDraft(settings, displays)
        draft.mouseWarpEnabled.toggle()
        let editor = openSettings(displays, folder: "config", deferSaves: false)
        var diagonal = MonitorRouting.seedLayout(from: displays)
        diagonal[2].gridRow = 1
        editor.monitors.storeRoutingLayout(diagonal, for: displays)
        let edited = try Data(contentsOf: settings.settingsFileURL)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .checkArrangement)
        XCTAssertEqual(settings.pointer.enabled, editor.pointer.enabled)
        XCTAssertEqual(try Data(contentsOf: settings.settingsFileURL), edited)
        XCTAssertEqual(displays.map { draft.cell(for: $0.id) }, diagonal.map(cell))

        draft.move(displays[2].id, direction: .up)
        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))
        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(cells(saved), MonitorRouting.seedLayout(from: displays).map(cell))
    }

    func testTheGuideShowsTheMacOSArrangementWhenTheSavedGridIsDeleted() throws {
        let displays = makeDisplays(3)
        let settings = try makeSettings(displays)
        settings.monitors.storeRoutingLayout(verticalGrid(displays), for: displays)
        settings.monitors.routingMode = .custom
        var draft = makeDraft(settings, displays)
        XCTAssertEqual(draft.arrangementID, settings.monitors.arrangements[0].id)

        draft.adoptUntouched(
            mouseWarpEnabled: true, routing: .init(mode: .custom, arrangements: []), monitors: displays
        )

        XCTAssertEqual(
            draft.routingSettings(monitors: displays)?.map(cell),
            MonitorRouting.seedLayout(from: displays).map(cell)
        )
        XCTAssertNil(draft.arrangementID)
    }

    func testOneAnswerAboutAFormulaSavesTheWholeSetupOrNothing() throws {
        let displays = makeDisplays(4)
        for deferSaves in [true, false] {
            for replace in [true, false] {
                let folder = "whole-\(deferSaves)-\(replace)"
                let first = try makeSettings(displays, homes: displays.prefix(3).map(home), folder: folder)
                first.workspaces.configurations += (4 ... 9).map {
                    WorkspaceConfiguration(name: String($0), monitorAssignment: home(displays[0]))
                }
                try replaceMouseWarpWithFormula(first.settingsFileURL)
                let settings = openSettings(displays, folder: folder, deferSaves: deferSaves)
                settings.formulaConfirmation.canPresent = { true }
                var hotkeyChanges = 0
                settings.onDynamicHotkeysChanged = { hotkeyChanges += 1 }
                let before = settings.toExport()
                let source = try Data(contentsOf: settings.settingsFileURL)
                var draft = makeDraft(settings, displays)
                draft.mouseWarpEnabled = false
                draft.addWorkspace(for: displays[3], in: displays)

                XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .needsConfirmation)
                XCTAssertEqual(settings.toExport(), before)
                XCTAssertEqual(try Data(contentsOf: settings.settingsFileURL), source)
                XCTAssertEqual(hotkeyChanges, 0)
                try settings.formulaConfirmation.answer(
                    XCTUnwrap(settings.formulaConfirmation.question).id, replace: replace
                )

                XCTAssertNil(settings.formulaConfirmation.question)
                let saved = openSettings(displays, folder: folder, deferSaves: false)
                XCTAssertEqual(saved.pointer.enabled, !replace)
                XCTAssertEqual(saved.monitors.arrangements.count, replace ? 1 : 0)
                XCTAssertEqual(saved.workspaces.configurations.count, replace ? 10 : 9)
                XCTAssertEqual(saved.hotkeyBindings.contains { $0.id == "switchWorkspace.9" }, replace)
                XCTAssertEqual(saved.workspaces.configurations, settings.workspaces.configurations)
            }
        }
    }

    func testTheRunningMouseWarpFollowsTheSettingsWhenAFormulaNeedsAnAnswer() throws {
        let displays = makeDisplays(3)
        for deferSaves in [true, false] {
            for replace in [true, false] {
                let folder = "running-\(deferSaves)-\(replace)"
                try replaceMouseWarpWithFormula(makeSettings(displays, folder: folder).settingsFileURL)
                let settings = openSettings(displays, folder: folder, deferSaves: deferSaves)
                settings.formulaConfirmation.canPresent = { true }
                var running = settings.pointer.enabled
                settings.onPointerSettingsChanged = { [weak settings] in
                    running = settings?.pointer.enabled ?? running
                }
                var draft = makeDraft(settings, displays)
                draft.mouseWarpEnabled = false

                XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .needsConfirmation)
                XCTAssertTrue(running, folder)
                try settings.formulaConfirmation.answer(
                    XCTUnwrap(settings.formulaConfirmation.question).id, replace: replace
                )

                XCTAssertEqual(running, !replace, folder)
                XCTAssertEqual(settings.pointer.enabled, !replace, folder)
            }
        }
    }

    func testAnAddedWorkspaceAndMouseWarpStillReportTheirChanges() throws {
        let displays = makeDisplays(4)
        let settings = try makeSettings(displays, homes: displays.prefix(3).map(home))
        settings.workspaces.configurations += (4 ... 9).map {
            WorkspaceConfiguration(name: String($0), monitorAssignment: home(displays[0]))
        }
        var reported = false
        settings.onDynamicHotkeysChanged = { [weak settings] in
            reported = settings?.hotkeyBindings.contains { $0.id == "switchWorkspace.9" } == true
        }
        var running = settings.pointer.enabled
        settings.onPointerSettingsChanged = { [weak settings] in running = settings?.pointer.enabled ?? running }
        var draft = makeDraft(settings, displays)
        draft.addWorkspace(for: displays[3], in: displays)
        draft.mouseWarpEnabled = !running
        let chosen = draft.mouseWarpEnabled

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: true))
        XCTAssertTrue(reported)
        XCTAssertEqual(running, chosen)
    }

    func testFinishAsksBeforeItReplacesAFormula() throws {
        let displays = makeDisplays(3)
        for deferSaves in [true, false] {
            let folder = "formula-\(deferSaves)"
            let file = try makeSettings(displays, folder: folder).settingsFileURL
            try replaceMouseWarpWithFormula(file)
            let settings = openSettings(displays, folder: folder, deferSaves: deferSaves)
            settings.formulaConfirmation.canPresent = { true }
            var draft = makeDraft(settings, displays)
            draft.mouseWarpEnabled = false

            XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .needsConfirmation)
            XCTAssertTrue(settings.pointer.enabled)
            settings.savePendingChanges()
            try settings.formulaConfirmation.answer(
                XCTUnwrap(settings.formulaConfirmation.question).id, replace: true
            )

            XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: false))
            XCTAssertFalse(openSettings(displays, folder: folder, deferSaves: false).pointer.enabled)
        }
    }

    func testFinishSavesTheWorkspaceThatWasAddedForADisplay() throws {
        let displays = makeDisplays(4)
        let settings = try makeSettings(displays, homes: displays.prefix(3).map(home))
        var draft = makeDraft(settings, displays)
        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .checkWorkspaces)
        draft.addWorkspace(for: displays[3], in: displays)

        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .saved(workspacesChanged: true))

        let saved = openSettings(displays, folder: "config", deferSaves: false)
        XCTAssertEqual(
            saved.workspaces.configurations.map(\.monitorAssignment),
            displays.prefix(3).map(home) + [.rank(4)]
        )
    }

    func testFinishSavesNothingWhenDisplaysChanged() throws {
        let displays = makeDisplays(4)
        let before = Array(displays.prefix(3))
        for now in [displays, Array(displays.prefix(2)), [displays[0], displays[1], displays[3]]] {
            let settings = try makeSettings(before, folder: UUID().uuidString)
            var draft = makeDraft(settings, before)
            let saved = settings.toExport()

            XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: now), .displaysChanged)
            XCTAssertEqual(settings.toExport(), saved)
        }
    }

    func testFinishChecksCoverageAgainWhenTheMainDisplayChanged() throws {
        let displays = makeDisplays(3)
        let homes = [home(displays[0]), .secondary, .tertiary]
        let settings = try makeSettings(displays, homes: homes, ranked: false)
        var draft = makeDraft(settings, displays)
        let now = displays.enumerated().map { makeDisplay($0.offset + 1, isMain: $0.offset == 2) }

        assertRefused(settings, &draft, now, uncovered: [now[2]])
    }

    private func replaceMouseWarpWithFormula(_ file: URL) throws {
        let source = try String(contentsOf: file, encoding: .utf8)
        let table = try XCTUnwrap(source.range(of: "mouseWarp = {"))
        let value = try XCTUnwrap(source.range(of: "enabled = true", range: table.upperBound ..< source.endIndex))
        try source.replacingCharacters(in: value, with: "enabled = not false")
            .write(to: file, atomically: true, encoding: .utf8)
    }

    private func assertRefused(
        _ settings: SettingsStore,
        _ draft: inout MonitorSetupDraft,
        _ displays: [Monitor],
        uncovered: [Monitor],
        line: UInt = #line
    ) {
        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .checkWorkspaces, line: line)
        XCTAssertEqual(settings.monitors.routingMode, .macOS, line: line)
        XCTAssertEqual(settings.monitors.arrangements, [], line: line)
        XCTAssertEqual(draft.uncoveredMonitors(in: displays).map(\.id), uncovered.map(\.id), line: line)
        let saved = settings.toExport()
        XCTAssertEqual(settings.finishMonitorSetup(&draft, monitors: displays), .checkWorkspaces, line: line)
        XCTAssertEqual(settings.toExport(), saved, line: line)
    }

    private func cells(_ settings: SettingsStore) -> [MonitorSetupDraft.Cell] {
        settings.monitors.arrangements.flatMap(\.monitors).map(cell)
    }

    private func cell(_ settings: MonitorRoutingSettings) -> MonitorSetupDraft.Cell {
        MonitorSetupDraft.Cell(column: settings.gridColumn, row: settings.gridRow)
    }

    private func verticalGrid(_ displays: [Monitor]) -> [MonitorRoutingSettings] {
        MonitorRouting.seedLayout(from: displays).enumerated().map { index, settings in
            var settings = settings
            settings.gridColumn = 0
            settings.gridRow = index
            return settings
        }
    }

    private func home(_ display: Monitor) -> MonitorAssignment {
        .specificDisplay(OutputId(from: display))
    }

    private func makeDraft(_ settings: SettingsStore, _ displays: [Monitor]) -> MonitorSetupDraft {
        MonitorSetupDraft(
            monitors: displays,
            routingMode: settings.monitors.routingMode,
            arrangements: settings.monitors.arrangements,
            mouseWarpEnabled: settings.pointer.enabled,
            workspaceConfigurations: settings.workspaces.configurations,
            monitorRanking: settings.monitors.ranking
        )
    }

    private func makeSettings(
        _ displays: [Monitor],
        homes: [MonitorAssignment]? = nil,
        ranked: Bool = true,
        folder: String = "config",
        deferSaves: Bool = false
    ) throws -> SettingsStore {
        let first = openSettings(displays, folder: folder, deferSaves: false)
        first.workspaces.configurations = (homes ?? displays.map(home)).enumerated().map { index, home in
            WorkspaceConfiguration(name: String(index + 1), monitorAssignment: home)
        }
        if ranked { first.monitors.ranking = displays.map(OutputId.init(from:)) }
        return openSettings(displays, folder: folder, deferSaves: deferSaves)
    }

    private func openSettings(_ displays: [Monitor], folder: String, deferSaves: Bool) -> SettingsStore {
        SettingsStore(
            persistence: SettingsFilePersistence(
                directory: directory.appendingPathComponent(folder),
                startWatching: false,
                deferSaves: deferSaves,
                monitorProvider: { displays }
            ),
            runtimeState: RuntimeStateStore(directory: directory.appendingPathComponent("state"), deferSaves: false)
        )
    }

    private func makeDisplays(_ count: Int) -> [Monitor] {
        (1 ... count).map { makeDisplay($0, isMain: $0 == 1) }
    }

    private func makeDisplay(_ index: Int, isMain: Bool) -> Monitor {
        let displayId = CGDirectDisplayID(970_000 + index)
        let frame = CGRect(x: CGFloat(index * 600), y: 0, width: 600, height: 400)
        return Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Display \(index)",
            displayUUID: String(format: "00000000-0000-4000-8000-%012d", index),
            isMain: isMain
        )
    }
}
