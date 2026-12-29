// Cell reset: a cell the player left long enough ago returns to its plugin state when
// the player enters it again (CK wiki "Cell Reset"). See docs/skyrim/world/cell-reset.md.

import OpenSkyActorsInterface
public import OpenSkyCells
import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyWorldState

/// One reset, for the runtime state readout.
nonisolated public struct CellResetRecord: Equatable, Sendable {
    public let location: CellSceneLocation
    public let resetReferences: [ReferenceKey]
}

/// An actor a cell reset resurrected. A living one goes through the same step.
nonisolated public struct ResurrectedActor: Equatable, Sendable {
    public let key: ReferenceKey
    public let wasDead: Bool
}

/// The record questions a reset asks, answered from the load-order stores.
public struct CellResetQueries {
    /// Whether the reference may return to its plugin state, such as a respawning
    /// actor or container. A No Respawn reference never reaches this test.
    public var respawns: (RuntimeReferenceEntry) -> Bool = { _ in true }
    /// Whether the cell's location is cleared, which waits `clearedHours`.
    public var isCleared: (CellScene) -> Bool = { _ in false }
    /// The cell's encounter zone has its "never resets" flag.
    public var neverResets: (CellScene) -> Bool = { _ in false }
    /// The same flag of the reference's own zone; nil without one, which follows the cell.
    public var ownZoneNeverResets: (RuntimeReferenceEntry) -> Bool? = { _ in nil }
    /// The inventory a reference that holds a quest item has after the reset. Nil drops
    /// the whole inventory, which builds again from the record.
    public var inventoryWithQuestItem: (RuntimeReferenceEntry) -> ReferenceInventoryState? =
        { _ in nil }

    public init() {}
}

@MainActor
public final class CellResetCoordinator {
    /// What resets. Enable state, created references, quest and script state do not.
    static let resetKinds: [WorldStateComponentKind] = [
        .death, .actorValues, .combat, .inventory, .activation, .lock, .deletion, .transform,
        .relocation, .harvest, .itemCopies
    ]

    public let store: WorldStateStore
    public let settings: CellResetSettings
    public let queries: CellResetQueries
    public let clock: () -> GameClock?
    public private(set) var lastReset: CellResetRecord?
    private var resurrected: [ResurrectedActor] = []
    /// The ledger entry of each attached cell.
    private var entries: [CellSceneLocation: CellSceneLocation] = [:]

    public init(
        store: WorldStateStore, settings: CellResetSettings = .vanilla,
        queries: CellResetQueries = CellResetQueries(),
        clock: @escaping () -> GameClock?
    ) {
        self.store = store
        self.settings = settings
        self.queries = queries
        self.clock = clock
    }

    private var now: Double? {
        clock().map { $0.totalGameSeconds / GameClock.secondsPerHour }
    }

    public var ledger: CellResetLedger {
        store.component(CellResetLedger.self, for: .player) ?? CellResetLedger()
    }

    /// A departure this far back marks a cell a script flagged for reset.
    static let forcedDeparture = -Double.infinity

    /// The entry of a cell is its record: cells of two worldspaces share grid coordinates.
    private static func entry(of scene: CellScene, at location: CellSceneLocation)
        -> CellSceneLocation
    {
        scene.referenceCell.map { .interior($0.cell) } ?? location
    }

    /// Papyrus `Cell.Reset`: the cell resets on its next load, even in a zone that never
    /// resets (<https://ck.uesp.net/wiki/Reset_-_Cell>).
    public func flagForReset(_ cell: FormID) {
        var ledger = ledger
        ledger.departures[.interior(cell)] = Self.forcedDeparture
        store.set(ledger, for: .player)
    }

    public func cellDetached(_ location: CellSceneLocation) {
        let entry = entries.removeValue(forKey: location) ?? location
        guard let now, ledger.departures[entry] != Self.forcedDeparture else { return }
        var ledger = ledger
        ledger.departures[entry] = now
        store.set(ledger, for: .player)
    }

    /// Resets `scene` when it is due and returns the references it reset.
    @discardableResult
    public func cellAttached(_ scene: CellScene) -> [ReferenceKey] {
        guard let location = scene.location else { return [] }
        let entry = Self.entry(of: scene, at: location)
        entries[location] = entry
        guard let now, let departure = ledger.departures[entry] else { return [] }
        var ledger = ledger
        ledger.departures[entry] = nil
        store.set(ledger, for: .player)
        let forced = departure == Self.forcedDeparture
        guard
            forced || settings.isDue(
                departedAt: departure,
                now: now,
                cleared: queries.isCleared(scene)
            )
        else { return [] }
        let cellNeverResets = queries.neverResets(scene)
        let reset = scene.references.sortedEntries().filter { entry in
            guard forced || !(queries.ownZoneNeverResets(entry) ?? cellNeverResets) else {
                return false
            }
            noteResurrection(of: entry)
            return reset(entry)
        }
        lastReset = CellResetRecord(location: location, resetReferences: reset.map(\.key))
        return reset.map(\.key)
    }

    /// The actors the resets since the last call resurrected.
    public func takeResurrected() -> [ResurrectedActor] {
        defer { resurrected = [] }
        return resurrected
    }

    /// Also an actor with no changes counts, as docs/skyrim/world/cell-reset.md says.
    private func noteResurrection(of entry: RuntimeReferenceEntry) {
        guard
            let actor = entry.placedActor, !actor.startsDead, !actor.isNoRespawn,
            store.delta(for: entry.key)?[.spawn] == nil, queries.respawns(entry)
        else { return }
        resurrected.append(ResurrectedActor(
            key: entry.key,
            wasDead: store.component(ActorDeathState.self, for: entry.key)?.isDead == true
        ))
    }

    /// Moves every departure back far enough that each cell resets on the next visit.
    @discardableResult
    func makeAllDue() -> Int {
        var ledger = ledger
        let wait = Double(max(settings.hours, settings.clearedHours)) + 1
        for (location, departure) in ledger.departures {
            ledger.departures[location] = departure - wait
        }
        store.set(ledger, for: .player)
        return ledger.departures.count
    }

    /// For a forced reset.
    var readout: String {
        let waiting = "Cells left behind: \(ledger.departures.count)"
        guard let lastReset else { return waiting + "  Last cell reset: none" }
        return waiting + "  Last cell reset: \(lastReset.location)"
            + " (\(lastReset.resetReferences.count) references)"
    }

    private func reset(_ entry: RuntimeReferenceEntry) -> Bool {
        guard
            let delta = store.delta(for: entry.key), delta[.spawn] == nil,
            entry.placedReference?.isNoRespawn != true, entry.placedActor?.isNoRespawn != true,
            queries.respawns(entry)
        else { return false }
        let inventory = queries.inventoryWithQuestItem(entry)
        var kept: Set<WorldStateComponentKind> = []
        if inventory != nil {
            kept = [.inventory, .itemCopies]
        }
        if isLoadDoor(entry, delta: delta) {
            kept.insert(.lock)
        }
        var changed = false
        for kind in Self.resetKinds where !kept.contains(kind) {
            changed = store.reset(kind, for: entry.key) || changed
        }
        changed = store.endLeveledRoll(of: entry.key) || changed
        if let inventory {
            changed = store.set(inventory, for: entry.key, in: delta.cell) || changed
        }
        return changed
    }

    /// Only a door with no teleport link locks again. A random door gets its link when used.
    private func isLoadDoor(_ entry: RuntimeReferenceEntry, delta: ReferenceStateDelta) -> Bool {
        entry.placedReference?.teleportDestination != nil
            || delta.component(ReferenceDoorLink.self) != nil
    }
}
