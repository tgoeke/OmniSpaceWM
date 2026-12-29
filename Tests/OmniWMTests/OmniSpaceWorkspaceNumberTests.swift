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

    private func key(_ id: String, _ settings: SettingsStore) -> HotkeyTrigger? {
        settings.hotkeyBindings.first { $0.id == id }?.binding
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
        SettingsStore(
            persistence: SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false),
            runtimeState: RuntimeStateStore(directory: directory.appendingPathComponent("state"), deferSaves: false)
        )
    }
}
