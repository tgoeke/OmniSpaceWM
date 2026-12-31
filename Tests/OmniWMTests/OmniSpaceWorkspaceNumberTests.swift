// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class OmniSpaceWorkspaceNumberTests: XCTestCase {
    private let switchID = "switchWorkspace.9"
    private let moveID = "moveToWorkspace.9"
    private let moveColumnID = "moveColumnToWorkspace.9"
    private let switchKey = HotkeyTrigger.chord(
        KeyBinding(keyCode: UInt32(kVK_ANSI_0), modifiers: UInt32(optionKey))
    )
    private let moveKey = HotkeyTrigger.chord(
        KeyBinding(keyCode: UInt32(kVK_ANSI_0), modifiers: UInt32(optionKey | shiftKey))
    )
    private let otherKey = HotkeyTrigger.chord(
        KeyBinding(keyCode: UInt32(kVK_F10), modifiers: UInt32(optionKey))
    )
    private let ten = WorkspaceConfiguration(name: "10")
    private var directory = URL(fileURLWithPath: "/")
    private var persistence: SettingsFilePersistence?

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniSpaceWorkspaceNumberTests-\(UUID().uuidString)", isDirectory: true)
        let root = directory
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    }

    func testNewSettingsShowEveryWorkspaceByItsNumber() {
        let settings = openSettings()

        XCTAssertEqual(settings.workspaces.configurations.map(\.effectiveDisplayName), (1 ... 9).map(String.init))
        XCTAssertTrue(settings.workspaces.configurations.allSatisfy { $0.displayName == nil })
    }

    func testSavedNamesAndIconsStay() {
        let first = openSettings()
        first.workspaces.configurations[5].displayName = "\u{2764}\u{FE0F}"
        first.workspaces.configurations[6].displayName = "Mail"

        let names = openSettings().workspaces.configurations.map(\.effectiveDisplayName)

        XCTAssertEqual(names, ["1", "2", "3", "4", "5", "\u{2764}\u{FE0F}", "Mail", "8", "9"])
    }

    func testWorkspaceTenGetsItsShortcutsAndKeepsThem() {
        let settings = openSettings()
        settings.workspaces.configurations.append(ten)

        assertKeys(settings, switchKey, moveKey)
        XCTAssertEqual(key(moveColumnID, settings), .unassigned)
        assertKeys(openSettings(), switchKey, moveKey)
    }

    func testWorkspacesFromElevenOnStartWithoutShortcuts() {
        let settings = openSettings()
        settings.workspaces.configurations.append(WorkspaceConfiguration(name: "11"))

        XCTAssertEqual(key("switchWorkspace.10", settings), .unassigned)
        XCTAssertEqual(key("moveToWorkspace.10", settings), .unassigned)
    }

    func testAShortcutThatUsesTheKeysStays() {
        let settings = openSettings()
        settings.updateTrigger(for: "openCommandPalette", newTrigger: switchKey)
        settings.workspaces.configurations.append(ten)

        for settings in [settings, openSettings()] {
            XCTAssertEqual(key("openCommandPalette", settings), switchKey)
            assertKeys(settings, .unassigned, moveKey)
        }
    }

    func testKeysWithOnlyOneSideOfAModifierAreAlsoTaken() throws {
        let settings = openSettings()
        let sided = try XCTUnwrap(HotkeyTrigger.fromHumanReadable("Left Option+0"))
        settings.updateTrigger(for: "openCommandPalette", newTrigger: sided)
        settings.workspaces.configurations.append(ten)

        assertKeys(settings, .unassigned, moveKey)
    }

    func testARemovedShortcutStaysRemoved() {
        let settings = openSettings()
        settings.workspaces.configurations.append(ten)
        settings.clearBinding(for: switchID)
        assertKeys(openSettings(), .unassigned, moveKey)

        settings.workspaces.configurations.removeLast()
        XCTAssertNil(key(switchID, settings))
        settings.workspaces.configurations.append(ten)
        assertKeys(settings, .unassigned, moveKey)
        assertKeys(openSettings(), .unassigned, moveKey)
    }

    func testAChoiceStaysWhileWorkspaceTenIsMissingAtTheStart() {
        let first = openSettings()
        first.workspaces.configurations.append(ten)
        first.updateTrigger(for: switchID, newTrigger: otherKey)
        first.clearBinding(for: moveID)
        first.workspaces.configurations.removeLast()

        let second = openSettings()
        XCTAssertNil(key(switchID, second))
        XCTAssertNil(key(moveID, second))
        second.liveWorkspaceNamesForHotkeys = { ["10"] }
        second.reconcileDynamicHotkeys()

        assertKeys(second, otherKey, .unassigned)
    }

    func testAKeptChoiceDoesNotTakeAKeyThatIsUsedNow() {
        let settings = openSettings()
        settings.workspaces.configurations.append(ten)
        settings.updateTrigger(for: switchID, newTrigger: otherKey)
        settings.workspaces.configurations.removeLast()
        settings.updateTrigger(for: "openCommandPalette", newTrigger: otherKey)
        settings.workspaces.configurations.append(ten)

        XCTAssertEqual(key("openCommandPalette", settings), otherKey)
        assertKeys(settings, .unassigned, moveKey)
    }

    func testOlderSettingsWithWorkspaceTenGetTheShortcutsUnlessTheyWereRemoved() throws {
        var export = SettingsExport.defaults()
        export.workspaceConfigurations.append(ten)
        try write(export)
        let older = openSettings()
        assertKeys(older, switchKey, moveKey)
        older.clearBinding(for: switchID)
        assertKeys(openSettings(), .unassigned, moveKey)

        try export.hotkeyBindings.append(
            XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: switchID, trigger: .unassigned))
        )
        try write(export)
        assertKeys(openSettings(), .unassigned, moveKey)
    }

    func testASavedDefaultShortcutDoesNotPreventAddingWorkspaceTen() throws {
        for changesOther in [true, false] {
            var export = SettingsExport.defaults()
            try export.hotkeyBindings.append(
                XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: switchID, trigger: switchKey))
            )
            try write(export)
            let settings = openSettings()
            if changesOther { settings.updateTrigger(for: "openCommandPalette", newTrigger: otherKey) }
            settings.workspaces.configurations.append(ten)

            XCTAssertNil(settings.configNotice)
            assertKeys(settings, switchKey, moveKey)
            assertKeys(openSettings(), switchKey, moveKey)
        }
    }

    func testChangingAShortcutKeepsTheOrderOfTheRowsInTheFile() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(SettingsFilePersistence.fileName)
        try Data("""
        return { hotkeys = {
            { id = "openCommandPalette", binding = "Option+F1" }, -- first
            { id = "moveToWorkspace.9", binding = "Option+F2" }, -- second
            { id = "toggleFullscreen", binding = "Option+F3" }, -- third
            { id = "switchWorkspace.9", binding = "Option+F4" }, -- fourth
        } }
        """.utf8).write(to: file)
        let settings = openSettings()
        settings.workspaces.configurations.append(ten)
        let source = try String(contentsOf: file, encoding: .utf8)

        settings.updateTrigger(for: "openCommandPalette", newTrigger: otherKey)

        XCTAssertNil(settings.configNotice)
        XCTAssertEqual(
            try String(contentsOf: file, encoding: .utf8),
            source.replacingOccurrences(of: "Option+F1\"", with: "Option+F10\"")
        )
        let rows = ["-- first", "-- second", "-- third", "-- fourth"].map { source.range(of: $0)?.lowerBound }
        XCTAssertEqual(rows, rows.compactMap(\.self).sorted())
    }

    func testAnotherShortcutCanChangeWhileTheNewOnesAreNotInTheFileYet() throws {
        var export = SettingsExport.defaults()
        export.workspaceConfigurations.append(ten)
        try write(export)
        openSettings().updateTrigger(for: "openCommandPalette", newTrigger: otherKey)

        let reopened = openSettings()
        XCTAssertEqual(key("openCommandPalette", reopened), otherKey)
        assertKeys(reopened, switchKey, moveKey)
    }

    func testWithoutWorkspaceTenNothingUsesTheKeys() {
        let settings = openSettings()
        settings.workspaces.configurations.append(ten)
        settings.workspaces.configurations.removeLast()

        for settings in [settings, openSettings()] {
            XCTAssertNil(key(switchID, settings))
            XCTAssertNil(key(moveID, settings))
            XCTAssertFalse(settings.hotkeyBindings.contains {
                $0.binding.conflicts(with: switchKey) || $0.binding.conflicts(with: moveKey)
            })
        }
    }

    func testResettingTheShortcutsGivesWorkspaceTenItsKeysAgain() {
        let settings = openSettings()
        settings.workspaces.configurations.append(ten)
        settings.clearBinding(for: switchID)
        settings.resetHotkeysToDefaults()
        assertKeys(settings, switchKey, moveKey)

        settings.clearBinding(for: switchID)
        settings.workspaces.configurations.removeLast()
        settings.resetHotkeysToDefaults()
        settings.workspaces.configurations.append(ten)
        assertKeys(settings, switchKey, moveKey)
    }

    func testAMoveColumnShortcutReturnsWithWorkspaceTen() {
        let first = openSettings()
        first.workspaces.configurations.append(ten)
        first.updateTrigger(for: moveColumnID, newTrigger: otherKey)
        first.workspaces.configurations.removeLast()

        for reopens in [false, true] {
            let settings = reopens ? openSettings() : first
            XCTAssertNil(key(moveColumnID, settings))
            settings.workspaces.configurations.append(ten)
            XCTAssertEqual(key(moveColumnID, settings), otherKey)
            assertKeys(settings, switchKey, moveKey)
            settings.workspaces.configurations.removeLast()
        }
    }

    func testResettingAShortcutOfWorkspaceTenLeavesAUsedKeyAlone() {
        let settings = openSettings()
        settings.updateTrigger(for: "openCommandPalette", newTrigger: switchKey)
        settings.workspaces.configurations.append(ten)
        settings.updateTrigger(for: switchID, newTrigger: otherKey)
        settings.clearBinding(for: moveID)

        settings.resetBindings(for: switchID)
        settings.resetBindings(for: moveID)

        XCTAssertEqual(key("openCommandPalette", settings), switchKey)
        assertKeys(settings, .unassigned, moveKey)
        XCTAssertTrue(HotkeyCenter.registrationPlan(for: settings.hotkeyBindings).failures.isEmpty)
    }

    func testAKeptHyperChoiceFollowsTheHyperModifiers() throws {
        defer { KeySymbolMapper.setHyperKeyModifiers(.default) }
        let settings = openSettings()
        settings.workspaces.configurations.append(ten)
        try settings.updateTrigger(for: switchID, newTrigger: XCTUnwrap(.fromHumanReadable("Hyper+F10")))
        settings.workspaces.configurations.removeLast()
        settings.hyperKeyModifiers = try XCTUnwrap(HyperKeyModifiers(carbonMask: UInt32(controlKey | cmdKey)))
        settings.workspaces.configurations.append(ten)

        XCTAssertEqual(key(switchID, settings)?.humanReadableString, "Hyper+F10")
        XCTAssertEqual(key(switchID, openSettings())?.humanReadableString, "Hyper+F10")
    }

    func testAKeptMouseButtonDoesNotBlockItsUseForOverviewOrHyper() throws {
        let button = try XCTUnwrap(HotkeyTrigger.fromHumanReadable("Option+MouseButton4"))
        for useButton: (SettingsStore) throws -> Void in [
            { try $0.setOverviewMouseButton(4) }, { try $0.setSystemHyperTrigger(.mouseButton(4)) }
        ] {
            let settings = openSettings()
            settings.workspaces.configurations.removeAll { $0.name == "10" }
            settings.workspaces.configurations.append(ten)
            settings.updateTrigger(for: switchID, newTrigger: button)
            settings.workspaces.configurations.removeLast()
            try useButton(settings)
            let changed = settings.toExport()

            XCTAssertNil(settings.configNotice)
            XCTAssertEqual(openSettings().toExport(), changed)
            settings.workspaces.configurations.append(ten)
            assertKeys(settings, .unassigned, moveKey)
            assertKeys(openSettings(), .unassigned, moveKey)
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testAKeyOfAMissingWorkspaceIsFree() throws {
        var export = SettingsExport.defaults()
        export.workspaceConfigurations.append(ten)
        try export.hotkeyBindings.append(
            XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "switchWorkspace.10", trigger: switchKey))
        )
        try write(export)

        assertKeys(openSettings(), switchKey, moveKey)
    }

    func testAReturningWorkspaceTenNeverTakesAShortcutHoweverItReturns() throws {
        for way in Return.allCases {
            for id in [switchID, moveID, moveColumnID] {
                let settings = openSettings()
                settings.workspaces.configurations.append(ten)
                settings.updateTrigger(for: id, newTrigger: otherKey)
                settings.workspaces.configurations.removeLast()
                settings.updateTrigger(for: "openCommandPalette", newTrigger: otherKey)

                let returned = try bringBackWorkspaceTen(settings, way)

                let context = "\(way) \(id)"
                XCTAssertEqual(key("openCommandPalette", returned), otherKey, context)
                XCTAssertEqual(key(id, returned), .unassigned, context)
                XCTAssertTrue(HotkeyCenter.registrationPlan(for: returned.hotkeyBindings).failures.isEmpty, context)
                try FileManager.default.removeItem(at: directory)
            }
        }
    }

    func testAReturningWorkspaceTenNeverTakesAKeyboardModeKeyHoweverItReturns() throws {
        let letter = KeyBinding(keyCode: UInt32(kVK_ANSI_J), modifiers: 0)
        for way in Return.allCases {
            let settings = openSettings()
            settings.workspaces.configurations.append(ten)
            settings.updateModeKey(for: moveColumnID, newModeKey: letter)
            settings.workspaces.configurations.removeLast()
            settings.updateModeKey(for: "toggleFullscreen", newModeKey: letter)

            let returned = try bringBackWorkspaceTen(settings, way)

            XCTAssertNil(modeKey(moveColumnID, returned), "\(way)")
            XCTAssertEqual(modeKey("toggleFullscreen", returned), letter, "\(way)")
            XCTAssertTrue(KeyboardModeTable(bindings: returned.hotkeyBindings).failures.isEmpty, "\(way)")
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testAShortcutAndAModeKeyWithTheSameKeyStayAfterARestart() throws {
        let function = KeyBinding(keyCode: UInt32(kVK_F10), modifiers: 0)
        for (shortcutID, modeID) in [(switchID, "toggleFullscreen"), ("toggleFullscreen", switchID)] {
            let settings = openSettings()
            settings.workspaces.configurations.append(ten)
            settings.updateModeKey(for: modeID, newModeKey: function)
            guard case .applied = HotkeyBindingEditor.capture(function, for: shortcutID, settings: settings)
            else { return XCTFail(shortcutID) }

            for settings in [settings, openSettings()] {
                XCTAssertEqual(key(shortcutID, settings), .chord(function))
                XCTAssertEqual(modeKey(modeID, settings), function)
                XCTAssertEqual(
                    KeyboardModeTable(bindings: settings.hotkeyBindings).failures.values.map(\.self),
                    [.overlapsShortcut]
                )
            }
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testAShortcutThatWasLeftToAnotherActionStaysUnassignedAfterARestart() throws {
        for kept in [nil, otherKey] {
            for way in [Return.fileReload, .start] {
                let used = kept ?? switchKey
                let first = openSettings()
                if let kept {
                    first.workspaces.configurations.append(ten)
                    first.updateTrigger(for: switchID, newTrigger: kept)
                    first.workspaces.configurations.removeLast()
                }
                first.updateTrigger(for: "openCommandPalette", newTrigger: used)
                let settings = try bringBackWorkspaceTen(first, way)
                assertKeys(settings, .unassigned, moveKey)
                settings.gaps.size += 1
                assertKeys(openSettings(), .unassigned, moveKey)

                settings.clearBinding(for: "openCommandPalette")

                XCTAssertNil(settings.configNotice)
                for settings in [settings, openSettings()] {
                    XCTAssertEqual(key("openCommandPalette", settings), .unassigned)
                    assertKeys(settings, .unassigned, moveKey)
                }
                settings.resetBindings(for: switchID)
                assertKeys(openSettings(), switchKey, moveKey)
                try FileManager.default.removeItem(at: directory)
            }
        }
    }

    func testAKeptKeyboardModeKeyReturnsIfItIsFree() throws {
        let letter = KeyBinding(keyCode: UInt32(kVK_ANSI_J), modifiers: 0)
        for way in Return.allCases {
            let settings = openSettings()
            settings.workspaces.configurations.append(ten)
            settings.updateModeKey(for: moveColumnID, newModeKey: letter)
            settings.workspaces.configurations.removeLast()

            let returned = try bringBackWorkspaceTen(settings, way)

            XCTAssertEqual(returned.hotkeyBindings.first { $0.id == moveColumnID }?.modeKey, letter)
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testWorkspaceTenStartsWithoutShortcutsAfterTheMouseFirstChoice() throws {
        let settings = openSettings()
        let setup = WelcomeSetup(settings: settings)
        setup.select(.macOS)
        setup.preset.replaceShortcuts = true
        XCTAssertTrue(setup.apply(), setup.errorMessage ?? "")
        XCTAssertFalse(try savedSource().contains(switchID))

        settings.workspaces.configurations.append(ten)

        assertKeys(settings, .unassigned, .unassigned)
        assertKeys(openSettings(), .unassigned, .unassigned)
        let source = try savedSource()
        XCTAssertEqual(source.components(separatedBy: "\"\(switchID)\"").count, 2)
        XCTAssertEqual(source.components(separatedBy: "\"\(moveID)\"").count, 2)
        XCTAssertFalse(source.contains(moveColumnID))

        let reopened = openSettings()
        reopened.updateTrigger(for: "switchWorkspace.0", newTrigger: otherKey)
        assertKeys(reopened, .unassigned, .unassigned)
        assertKeys(openSettings(), .unassigned, .unassigned)

        reopened.resetBindings(for: switchID)
        assertKeys(openSettings(), switchKey, .unassigned)
        reopened.resetHotkeysToDefaults()
        assertKeys(openSettings(), switchKey, moveKey)
    }

    func testAnyShortcutOfAnotherWorkspaceGivesWorkspaceTenItsKeys() {
        for id in ["switchWorkspace.0", "moveToWorkspace.4", "moveColumnToWorkspace.8", "switchWorkspace.10"] {
            let settings = openSettings()
            clearWorkspaceShortcuts(settings)
            settings.workspaces.configurations.append(WorkspaceConfiguration(name: "11"))
            settings.updateTrigger(for: id, newTrigger: otherKey)
            settings.workspaces.configurations.append(ten)

            assertKeys(settings, switchKey, moveKey)
            assertKeys(openSettings(), switchKey, moveKey)
            XCTAssertNoThrow(try FileManager.default.removeItem(at: directory))
        }
    }

    func testOtherShortcutsDoNotGiveWorkspaceTenItsKeys() {
        let settings = openSettings()
        clearWorkspaceShortcuts(settings)
        settings.updateTrigger(for: "switchWorkspace.next", newTrigger: otherKey)
        settings.workspaces.configurations.append(ten)

        assertKeys(settings, .unassigned, .unassigned)
        assertKeys(openSettings(), .unassigned, .unassigned)
    }

    func testWorkspaceTenKeepsItsShortcutsWhenTheOthersAreCleared() {
        let first = openSettings()
        first.workspaces.configurations.append(ten)
        clearWorkspaceShortcuts(first)

        assertKeys(first, switchKey, moveKey)
        assertKeys(openSettings(), switchKey, moveKey)

        first.workspaces.configurations.removeLast()
        for reopens in [false, true] {
            let settings = reopens ? openSettings() : first
            settings.workspaces.configurations.append(ten)
            assertKeys(settings, switchKey, moveKey)
            settings.workspaces.configurations.removeLast()
        }
    }

    func testAWorkspaceTenWithoutSavedShortcutsStaysWithoutThem() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("""
        return {
            hotkeys = { { id = "openCommandPalette", binding = "Option+F1" } },
            workspaces = { { id = "\(ten.id)", name = "10", layoutType = "niri", monitorAssignment = { type = "main" } } },
        }
        """.utf8).write(to: directory.appendingPathComponent(SettingsFilePersistence.fileName))
        let settings = openSettings()
        XCTAssertNil(settings.configNotice)
        assertKeys(settings, .unassigned, .unassigned)

        settings.gaps.size += 1
        XCTAssertFalse(try savedSource().contains(switchID))
        assertKeys(openSettings(), .unassigned, .unassigned)

        settings.updateTrigger(for: "switchWorkspace.0", newTrigger: otherKey)
        assertKeys(settings, .unassigned, .unassigned)
        assertKeys(openSettings(), .unassigned, .unassigned)
    }

    func testShortcutsThatStartedUnassignedStayUnassignedWhenWorkspaceTenReturns() {
        let first = openSettings()
        clearWorkspaceShortcuts(first)
        first.workspaces.configurations.append(ten)
        first.workspaces.configurations.removeLast()
        first.resetBindings(for: "switchWorkspace.0")

        for reopens in [false, true] {
            let settings = reopens ? openSettings() : first
            settings.workspaces.configurations.append(ten)
            assertKeys(settings, .unassigned, .unassigned)
            settings.workspaces.configurations.removeLast()
        }
    }

    func testWorkspaceTenKeepsItsKeysWhenTheOnlyOtherShortcutBelongsToARemovedWorkspace() throws {
        for editsFile in [false, true] {
            let settings = openSettings()
            settings.liveWorkspaceNamesForHotkeys = { ["11"] }
            settings.workspaces.configurations.append(WorkspaceConfiguration(name: "11"))
            clearWorkspaceShortcuts(settings)
            settings.updateTrigger(for: "switchWorkspace.10", newTrigger: otherKey)
            settings.workspaces.configurations.append(ten)
            if editsFile {
                var export = settings.toExport()
                export.workspaceConfigurations.removeAll { $0.name == "11" }
                export.hotkeyBindings.removeAll { HotkeyBindingRegistry.isWorkspaceTen($0.id) }
                try write(export)
                persistence?.handlePossibleSettingsFileChange()
            } else {
                settings.workspaces.configurations.removeAll { $0.name == "11" }
            }
            XCTAssertFalse(try savedSource().contains(switchID))
            assertKeys(settings, switchKey, moveKey)

            let reopened = openSettings()
            XCTAssertNil(key("switchWorkspace.10", reopened))
            assertKeys(reopened, switchKey, moveKey)
            reopened.updateTrigger(for: "openCommandPalette", newTrigger: otherKey)
            XCTAssertNil(reopened.configNotice)
            assertKeys(openSettings(), switchKey, moveKey)
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testASavedDefaultShortcutStaysWhenTheOthersAreClearedBeforeWorkspaceTenReturns() throws {
        for reopens in [false, true] {
            var export = SettingsExport.defaults()
            try export.hotkeyBindings.append(
                XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: switchID, trigger: switchKey))
            )
            try write(export)
            var settings = openSettings()
            settings.workspaces.configurations.append(WorkspaceConfiguration(name: "11"))
            clearWorkspaceShortcuts(settings)
            XCTAssertNil(key(switchID, settings))
            if reopens { settings = openSettings() }
            settings.workspaces.configurations.append(ten)

            assertKeys(settings, switchKey, .unassigned)
            assertKeys(openSettings(), switchKey, .unassigned)
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testTheNoteInSettingsDescribesNumbersNamesAndShortcuts() {
        XCTAssertEqual(
            WorkspaceConfigurationAddPolicy.footerText,
            "Each workspace has a number, and you can give it a name. Workspace 10 uses Option + 0 and Option + Shift + 0 if those keys are free. From workspace 11 on, assign shortcuts in Keyboard Shortcuts."
        )
    }

    private func clearWorkspaceShortcuts(_ settings: SettingsStore) {
        for number in 0 ..< 9 {
            for kind in WorkspaceNumberActionKind.allCases {
                settings.clearBinding(for: "\(kind.rawValue).\(number)")
            }
        }
    }

    private func savedSource() throws -> String {
        try String(contentsOf: directory.appendingPathComponent(SettingsFilePersistence.fileName), encoding: .utf8)
    }

    private enum Return: CaseIterable {
        case settingsWindow, liveWorkspace, fileReload, start
    }

    private func bringBackWorkspaceTen(_ settings: SettingsStore, _ way: Return) throws -> SettingsStore {
        switch way {
        case .settingsWindow:
            settings.workspaces.configurations.append(ten)
        case .liveWorkspace:
            settings.liveWorkspaceNamesForHotkeys = { ["10"] }
            settings.reconcileDynamicHotkeys()
        case .fileReload,
             .start:
            var export = settings.toExport()
            export.workspaceConfigurations.append(ten)
            try write(export)
            if way == .start { return openSettings() }
            persistence?.handlePossibleSettingsFileChange()
        }
        return settings
    }

    private func key(_ id: String, _ settings: SettingsStore) -> HotkeyTrigger? {
        settings.hotkeyBindings.first { $0.id == id }?.binding
    }

    private func modeKey(_ id: String, _ settings: SettingsStore) -> KeyBinding? {
        settings.hotkeyBindings.first { $0.id == id }?.modeKey
    }

    private func assertKeys(
        _ settings: SettingsStore, _ switchTo: HotkeyTrigger, _ move: HotkeyTrigger, line: UInt = #line
    ) {
        XCTAssertEqual(key(switchID, settings), switchTo, line: line)
        XCTAssertEqual(key(moveID, settings), move, line: line)
    }

    private func write(_ export: SettingsExport) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try SettingsLuauDocument.initialSource(export)
            .write(to: directory.appendingPathComponent(SettingsFilePersistence.fileName))
    }

    private func openSettings() -> SettingsStore {
        let persistence = SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false)
        self.persistence = persistence
        return SettingsStore(
            persistence: persistence,
            runtimeState: RuntimeStateStore(directory: directory.appendingPathComponent("state"), deferSaves: false)
        )
    }
}
