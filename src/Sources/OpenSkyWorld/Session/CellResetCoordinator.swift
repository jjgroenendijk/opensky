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

/// An encounter zone as a reset sees it.
nonisolated public struct CellResetZone: Equatable, Sendable {
    public let key: ReferenceKey
    public let neverResets: Bool
    public let isCleared: Bool

    public init(key: ReferenceKey, neverResets: Bool = false, isCleared: Bool = false) {
        self.key = key
        self.neverResets = neverResets
        self.isCleared = isCleared
    }
}

/// The encounter zone that a reference names itself.
nonisolated public enum OwnResetZone: Equatable, Sendable {
    case sameAsCell
    /// It names the "no zone" record.
    case noZone
    case zone(CellResetZone)
}

/// The record questions a reset asks, answered from the load-order stores.
public struct CellResetQueries {
    /// Whether the reference may return to its plugin state, such as a respawning
    /// actor or container. A No Respawn reference never reaches this test.
    public var respawns: (RuntimeReferenceEntry) -> Bool = { _ in true }
    /// Whether the cell's location is cleared, which waits `clearedHours`.
    public var isCleared: (CellScene) -> Bool = { _ in false }
    /// The cell's encounter zone. Nil without one: the cell then uses its own clock.
    public var zone: (CellScene) -> CellResetZone? = { _ in nil }
    public var ownZone: (RuntimeReferenceEntry) -> OwnResetZone = { _ in .sameAsCell }
    /// Whether a quest keeps the reference: it is a quest object or holds a quest item.
    public var isKeptByQuest: (RuntimeReferenceEntry) -> Bool = { _ in false }
    /// The inventory a reference that holds a quest item has after the reset. Nil drops
    /// the whole inventory, which builds again from the record.
    public var inventoryWithQuestItem: (RuntimeReferenceEntry) -> ReferenceInventoryState? =
        { _ in nil }
    /// Whether a quest alias holds the item.
    public var isQuestItem: (FormID) -> Bool = { _ in false }
    public var isContainer: (RuntimeReferenceEntry) -> Bool = { _ in false }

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
    private var removed: [ReferenceKey] = []
    private var attached: [CellSceneLocation: AttachedCell] = [:]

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

    private struct AttachedCell {
        /// Its place in the ledger.
        let entry: CellSceneLocation
        let zone: ReferenceKey?
    }

    /// A departure this far back marks a cell a script flagged for reset.
    static let forcedDeparture = -Double.infinity
    /// A body that is not due goes after more than this many game hours away.
    private static let bodyHours: Double = 24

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
        let cell = attached.removeValue(forKey: location)
        let entry = cell?.entry ?? location
        guard let now else { return }
        var ledger = ledger
        if ledger.departures[entry] != Self.forcedDeparture {
            ledger.departures[entry] = now
        }
        if let zone = cell?.zone, !isInside(zone) {
            ledger.zoneDepartures[zone] = now
        }
        store.set(ledger, for: .player)
    }

    private func isInside(_ zone: ReferenceKey) -> Bool {
        attached.values.contains { $0.zone == zone }
    }

    /// Resets `scene` when it is due and returns the references it reset.
    @discardableResult
    public func cellAttached(_ scene: CellScene) -> [ReferenceKey] {
        guard let location = scene.location else { return [] }
        let entry = Self.entry(of: scene, at: location)
        let zone = queries.zone(scene)
        let entersZone = zone.map { !isInside($0.key) } ?? false
        attached[location] = AttachedCell(entry: entry, zone: zone?.key)
        guard let now else { return [] }
        var ledger = ledger
        if entersZone, let zone {
            ledger.enter(zone.key, at: now, cleared: zone.isCleared, settings: settings)
        }
        let departure = ledger.departures.removeValue(forKey: entry)
        store.set(ledger, for: .player)
        guard let departure else { return [] }
        let visit = Visit(
            scene: scene, location: location, departure: departure, now: now, zone: zone,
            ledger: ledger
        )
        let reset = scene.references.sortedEntries().filter { reset($0, in: visit) }
        if visit.isForced || !reset.isEmpty || isDue(departedAt: departure, zone: zone, in: visit) {
            lastReset = CellResetRecord(location: location, resetReferences: reset.map(\.key))
        }
        return reset.map(\.key)
    }

    /// One arrival in a cell the player had left.
    private struct Visit {
        let scene: CellScene
        let location: CellSceneLocation
        let departure: Double
        let now: Double
        let zone: CellResetZone?
        let ledger: CellResetLedger

        var isForced: Bool {
            departure == CellResetCoordinator.forcedDeparture
        }
    }

    private func isDue(
        departedAt departure: Double, zone: CellResetZone?, in visit: Visit
    ) -> Bool {
        guard let zone else {
            return settings.isDue(
                departedAt: departure, now: visit.now, cleared: queries.isCleared(visit.scene)
            )
        }
        return !zone.neverResets && visit.ledger.isDue(departedAt: departure, in: zone.key)
    }

    private func reset(_ entry: RuntimeReferenceEntry, in visit: Visit) -> Bool {
        if store.delta(for: entry.key)?[.spawn] != nil {
            removePlayMade(entry, in: visit)
            return false
        }
        let zone = switch queries.ownZone(entry) {
        case .sameAsCell: visit.zone
        case .noZone: CellResetZone?.none
        case let .zone(own): own
        }
        let departure = departure(of: entry, in: visit)
        let isDue = visit.isForced
            || departure.map { self.isDue(departedAt: $0, zone: zone, in: visit) } ?? false
        if removesBody(entry, isDue: isDue, hoursAway: departure.map { visit.now - $0 }) {
            remove(entry.key, in: visit)
            return false
        }
        guard isDue else { return false }
        noteResurrection(of: entry)
        return reset(entry)
    }

    /// The hour the reference left the loaded area. A body that lies in another cell counts by
    /// that cell, and nil means it is still loaded there.
    private func departure(of entry: RuntimeReferenceEntry, in visit: Visit) -> Double? {
        guard
            isDead(entry.key),
            let lies = store.component(ReferenceRelocation.self, for: entry.key)?.location,
            lies != visit.location
        else { return visit.departure }
        guard attached[lies] == nil else { return nil }
        return visit.ledger.departures[lies] ?? visit.departure
    }

    private func isDead(_ key: ReferenceKey) -> Bool {
        store.component(ActorDeathState.self, for: key)?.isDead == true
    }

    /// See the table on docs/skyrim/world/cell-reset.md#what-resets.
    private func removesBody(
        _ entry: RuntimeReferenceEntry, isDue: Bool, hoursAway: Double?
    ) -> Bool {
        guard
            let actor = entry.placedActor, !actor.startsDead, !actor.isInitiallyDisabled,
            isDead(entry.key),
            store.component(ReferenceDeletionState.self, for: entry.key) != .deleted
        else { return false }
        let goes = isDue
            ? actor.isNoRespawn || !queries.respawns(entry)
            : hoursAway.map { $0 > Self.bodyHours } ?? false
        return goes && !queries.isKeptByQuest(entry)
    }

    /// Only a script's reset deletes what was made at runtime.
    private func removePlayMade(_ entry: RuntimeReferenceEntry, in visit: Visit) {
        guard visit.isForced, !queries.isKeptByQuest(entry) else { return }
        removed.append(entry.key)
        store.reset(entry.key)
    }

    private func remove(_ key: ReferenceKey, in visit: Visit) {
        removed.append(key)
        store.set(ReferenceDeletionState.deleted, for: key, in: visit.location)
    }

    /// What the resets since the last call took out of the world.
    public func takeRemoved() -> [ReferenceKey] {
        defer { removed = [] }
        return removed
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
        // The next entry notes a reset hour that is later than every departure.
        for (zone, departure) in ledger.zoneDepartures {
            ledger.zoneDepartures[zone] = departure - wait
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
