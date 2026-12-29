// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import OmniWMAutomation
import OmniWMIPC

struct MonitorSetupDraft {
    struct Cell: Hashable {
        var column: Int
        var row: Int

        func moved(_ direction: Direction) -> Cell {
            switch direction {
            case .left:
                Cell(column: column - 1, row: row)
            case .right:
                Cell(column: column + 1, row: row)
            case .up:
                Cell(column: column, row: row - 1)
            case .down:
                Cell(column: column, row: row + 1)
            }
        }
    }

    enum Readiness: Equatable {
        case ready
        case disconnected
        case monitorConfigurationChanged
    }

    private(set) var arrangementID: MonitorArrangement.ID?
    private(set) var monitorIDs: Set<Monitor.ID>
    private(set) var cells: [Monitor.ID: Cell]
    private(set) var mouseWarpChoice: Bool?
    var mouseWarpEnabled: Bool {
        get { mouseWarpChoice ?? savedMouseWarpEnabled }
        set { mouseWarpChoice = newValue }
    }

    private(set) var workspaceConfigurations: [WorkspaceConfiguration]
    private let monitorIdentities: Set<OutputId>
    private(set) var monitorRanking: [OutputId]
    private var savedWorkspaceConfigurations: [WorkspaceConfiguration]
    private var draftCreatedWorkspaceIDs: Set<WorkspaceConfiguration.ID>
    private var savedMouseWarpEnabled: Bool
    private var savedLayout: [MonitorRoutingSettings]?
    private var hasSeenSavedLayout: Bool
    private var hasEditedGrid = false

    init(
        monitors: [Monitor],
        routingMode: MonitorRoutingMode,
        arrangements: [MonitorArrangement],
        mouseWarpEnabled: Bool,
        workspaceConfigurations: [WorkspaceConfiguration],
        monitorRanking: [OutputId] = []
    ) {
        monitorIDs = Set(monitors.map(\.id))
        monitorIdentities = Set(monitors.map(OutputId.init(from:)))
        self.monitorRanking = monitorRanking
        savedMouseWarpEnabled = mouseWarpEnabled
        savedWorkspaceConfigurations = workspaceConfigurations
        self.workspaceConfigurations = Self.sorted(workspaceConfigurations)
        draftCreatedWorkspaceIDs = []

        let saved = Self.savedArrangement(for: monitors, mode: routingMode, in: arrangements)
        arrangementID = saved?.id
        savedLayout = saved?.monitors
        hasSeenSavedLayout = saved != nil
        cells = Self.cells(for: monitors, in: saved?.monitors ?? MonitorRouting.seedLayout(from: monitors))
    }

    private static func savedArrangement(
        for monitors: [Monitor],
        mode: MonitorRoutingMode,
        in arrangements: [MonitorArrangement]
    ) -> (id: MonitorArrangement.ID, monitors: [MonitorRoutingSettings])? {
        guard mode == .custom,
              let index = MonitorRouting.arrangementIndex(for: monitors, in: arrangements),
              let layout = MonitorRouting.completeLayout(arrangements[index].monitors, for: monitors)
        else { return nil }
        return (arrangements[index].id, layout)
    }

    private static func cells(
        for monitors: [Monitor],
        in layout: [MonitorRoutingSettings]
    ) -> [Monitor.ID: Cell] {
        var initialCells: [Monitor.ID: Cell] = [:]
        initialCells.reserveCapacity(monitors.count)
        var occupiedCells = Set<Cell>()
        occupiedCells.reserveCapacity(monitors.count)

        for (monitor, settings) in zip(monitors, layout) {
            var cell = Cell(column: settings.gridColumn, row: settings.gridRow)
            while occupiedCells.contains(cell) {
                cell.column += 1
            }
            occupiedCells.insert(cell)
            initialCells[monitor.id] = cell
        }

        MonitorRoutingGridEditor.normalizeAndCompact(&initialCells)
        return initialCells
    }

    var isCardinallyConnected: Bool {
        Self.isCardinallyConnected(cells)
    }

    private static func isCardinallyConnected(_ cells: [Monitor.ID: Cell]) -> Bool {
        guard !cells.isEmpty else { return false }
        guard Set(cells.values).count == cells.count else { return false }

        var remaining = Set(cells.keys)
        guard let first = remaining.popFirst() else { return false }
        var frontier = [first]

        while let current = frontier.popLast() {
            guard let currentCell = cells[current] else { continue }
            let neighbors = remaining.filter { candidate in
                guard let candidateCell = cells[candidate] else { return false }
                return candidateCell.column == currentCell.column || candidateCell.row == currentCell.row
            }
            remaining.subtract(neighbors)
            frontier.append(contentsOf: neighbors)
        }

        return remaining.isEmpty
    }

    func cell(for monitorID: Monitor.ID) -> Cell? {
        cells[monitorID]
    }

    mutating func place(_ monitorID: Monitor.ID, at destination: Cell) {
        let previous = cells
        MonitorRoutingGridEditor.place(monitorID, at: destination, cells: &cells)
        if cells != previous { hasEditedGrid = true }
    }

    mutating func move(_ monitorID: Monitor.ID, direction: Direction) {
        guard let source = cells[monitorID] else { return }
        place(monitorID, at: source.moved(direction))
    }

    func readiness(for monitors: [Monitor]) -> Readiness {
        guard Set(monitors.map(\.id)) == monitorIDs,
              Set(monitors.map(OutputId.init(from:))) == monitorIdentities
        else {
            return .monitorConfigurationChanged
        }
        return isCardinallyConnected ? .ready : .disconnected
    }

    func routingSettings(monitors: [Monitor]) -> [MonitorRoutingSettings]? {
        guard readiness(for: monitors) == .ready else { return nil }
        let routingCells = cells.mapValues { cell in
            (column: cell.column, row: cell.row)
        }
        return MonitorSettingsTabModel.routingSettingsAfterEdit(
            monitors: monitors,
            cells: routingCells
        )
    }

    func routingSettingsToSave(monitors: [Monitor]) -> [MonitorRoutingSettings]? {
        hasEditedGrid || !hasSeenSavedLayout ? routingSettings(monitors: monitors) : nil
    }

    mutating func adoptSaved(ranking: [OutputId], workspaceConfigurations saved: [WorkspaceConfiguration]) -> Bool {
        var changed = false
        if ranking != monitorRanking {
            monitorRanking = ranking
            changed = true
        }
        if !Self.isSame(saved, savedWorkspaceConfigurations) {
            savedWorkspaceConfigurations = saved
            let configurations = Self.sorted(saved)
            if !Self.isSame(configurations, workspaceConfigurations) {
                workspaceConfigurations = configurations
                draftCreatedWorkspaceIDs = []
                changed = true
            }
        }
        return changed
    }

    mutating func adoptUntouched(
        mouseWarpEnabled saved: Bool,
        routing: SettingsExport.Routing,
        monitors: [Monitor]
    ) {
        savedMouseWarpEnabled = saved
        guard Set(monitors.map(\.id)) == monitorIDs else { return }
        let arrangement = Self.savedArrangement(for: monitors, mode: routing.mode, in: routing.arrangements)
        arrangementID = arrangement?.id
        guard arrangement?.monitors != savedLayout else { return }
        savedLayout = arrangement?.monitors
        if savedLayout != nil { hasSeenSavedLayout = true }
        guard !hasEditedGrid else { return }
        let latest = Self.cells(for: monitors, in: savedLayout ?? MonitorRouting.seedLayout(from: monitors))
        if savedLayout != nil || Self.isCardinallyConnected(latest) { cells = latest }
    }

    private static func isSame(_ first: [WorkspaceConfiguration], _ second: [WorkspaceConfiguration]) -> Bool {
        first == second && first.map(\.homeDisplayName) == second.map(\.homeDisplayName)
    }

    private static func sorted(_ configurations: [WorkspaceConfiguration]) -> [WorkspaceConfiguration] {
        configurations.sorted { WorkspaceIDPolicy.sortsBefore($0.name, $1.name) }
    }

    func uncoveredMonitors(in monitors: [Monitor]) -> [Monitor] {
        let sortedMonitors = Monitor.sortedByPosition(monitors)
        let coveredMonitorIDs = Set(workspaceConfigurations.compactMap { configuration in
            configuration.monitorAssignment
                .toMonitorDescription()
                .resolveMonitor(sortedMonitors: sortedMonitors, ranking: monitorRanking)?
                .id
        })
        return sortedMonitors.filter { !coveredMonitorIDs.contains($0.id) }
    }

    func hasWorkspaceCoverage(in monitors: [Monitor]) -> Bool {
        !monitors.isEmpty && uncoveredMonitors(in: monitors).isEmpty
    }

    mutating func addWorkspace(for monitor: Monitor, in monitors: [Monitor]) {
        let rank = MonitorRanking.roleOrder(
            ranking: monitorRanking,
            sortedMonitors: Monitor.sortedByPosition(monitors)
        ).firstIndex(where: { $0.id == monitor.id }).map { $0 + 1 }
        let assignment: MonitorAssignment = if let rank, MonitorRanking.isAssignable(rank) {
            .rank(rank)
        } else {
            .specificDisplay(OutputId(from: monitor))
        }
        let configuration = WorkspaceConfiguration(
            name: WorkspaceConfigurationAddPolicy.nextAvailableWorkspaceName(
                in: workspaceConfigurations
            ),
            monitorAssignment: assignment,
            layoutType: .defaultLayout
        )
        workspaceConfigurations.append(configuration)
        workspaceConfigurations.sort { WorkspaceIDPolicy.sortsBefore($0.name, $1.name) }
        draftCreatedWorkspaceIDs.insert(configuration.id)
    }

    mutating func removeDraftCreatedWorkspace(_ workspaceID: WorkspaceConfiguration.ID) {
        guard draftCreatedWorkspaceIDs.remove(workspaceID) != nil else { return }
        workspaceConfigurations.removeAll { $0.id == workspaceID }
    }

    func isDraftCreatedWorkspace(_ workspaceID: WorkspaceConfiguration.ID) -> Bool {
        draftCreatedWorkspaceIDs.contains(workspaceID)
    }

    func monitorAssignment(for workspaceID: WorkspaceConfiguration.ID) -> MonitorAssignment? {
        workspaceConfigurations.first(where: { $0.id == workspaceID })?.monitorAssignment
    }

    mutating func setMonitorAssignment(
        _ assignment: MonitorAssignment,
        for workspaceID: WorkspaceConfiguration.ID
    ) {
        if case let .rank(rank) = assignment, !MonitorRanking.isAssignable(rank) { return }
        guard let index = workspaceConfigurations.firstIndex(where: { $0.id == workspaceID }) else {
            return
        }
        workspaceConfigurations[index].monitorAssignment = assignment
    }
}

enum MonitorRoutingGridEditor {
    static func place(
        _ monitorID: Monitor.ID,
        at destination: MonitorSetupDraft.Cell,
        cells: inout [Monitor.ID: MonitorSetupDraft.Cell]
    ) {
        guard let source = cells[monitorID] else { return }
        if let occupant = cells.first(where: {
            $0.key != monitorID && $0.value == destination
        })?.key {
            cells[occupant] = source
        }
        cells[monitorID] = destination
        normalizeAndCompact(&cells)
    }

    static func normalizeAndCompact(_ cells: inout [Monitor.ID: MonitorSetupDraft.Cell]) {
        let columns = Array(Set(cells.values.map(\.column))).sorted()
        let rows = Array(Set(cells.values.map(\.row))).sorted()
        let normalizedColumns = Dictionary(uniqueKeysWithValues: columns.enumerated().map { ($1, $0) })
        let normalizedRows = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1, $0) })

        cells = cells.mapValues { cell in
            MonitorSetupDraft.Cell(
                column: normalizedColumns[cell.column] ?? 0,
                row: normalizedRows[cell.row] ?? 0
            )
        }
    }
}

extension WorkspaceConfiguration {
    fileprivate var homeDisplayName: String? {
        guard case let .specificDisplay(output) = monitorAssignment else { return nil }
        return output.name
    }
}
