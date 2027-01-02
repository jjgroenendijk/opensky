// The factions, spells, and items a quest alias gives the reference in it, applied
// through the script bridge and the inventory (docs/skyrim/quests/state.md), and the cells
// an alias search walks
// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension StoryWorldAdapter {
    func giveAliasData(_ changes: [QuestAliasDataChange]) {
        AliasGifts(host: self).giveAliasData(changes)
    }

    private func take(
        _ change: QuestAliasDataChange,
        through bridge: some PapyrusWorldStateBridgePort
    ) {
        for faction in change.factions {
            bridge.removeFromFaction(change.reference, faction: ReferenceKey(resolved: faction))
        }
        for spell in change.spells {
            bridge.removeSpell(ReferenceKey(resolved: spell), from: change.reference)
        }
    }
}

extension StoryWorldAdapter {
    /// Gives a quest alias its items.
    struct AliasGifts {
        let host: StoryWorldAdapter

        func giveAliasData(_ changes: [QuestAliasDataChange]) {
            let game = host.game
            guard let bridge = game.scripts.bridge else { return }
            for change in changes {
                if change.entered {
                    give(change, through: bridge)
                } else {
                    host.take(change, through: bridge)
                }
            }
        }

        func give(
            _ change: QuestAliasDataChange,
            through bridge: some PapyrusWorldStateBridgePort
        ) {
            let game = host.game
            for faction in change.factions {
                bridge.addToFaction(change.reference, faction: ReferenceKey(resolved: faction))
            }
            for spell in change.spells {
                bridge.addSpell(ReferenceKey(resolved: spell), to: change.reference)
            }
            for entry in change.items {
                guard let item = bridge.formIDResolver?.localFormID(of: entry.item)
                else { continue }
                _ = game.inventory.scriptItems.scriptAddItem(
                    item, count: entry.count, to: change.reference
                )
            }
        }
    }
}

extension StoryWorldAdapter {
    /// Each persistent reference's worldspace; interior ones are left out.
    static func persistentWorlds(of locations: LocationStore) -> [ReferenceKey: ResolvedFormID] {
        var worlds: [ReferenceKey: ResolvedFormID] = [:]
        for placement in locations.persistentPlacements {
            worlds[placement.key] = placement.worldspace
        }
        return worlds
    }
}

/// Which references a quest alias search may pick, by the cells searched.
enum SearchedCells {
    /// Limits `search` to the searched cells: the loaded references by the resident
    /// worldspace, the persistent ones by the worldspace whose persistent cell holds them.
    static func limit(
        _ search: inout QuestReferenceSearch, locations: LocationStore,
        residentWorldspace: String?, persistentWorlds: [ReferenceKey: ResolvedFormID]
    ) {
        let ranges = locations.worldspaceCellRanges
        let loaded = search.references
        let residentRange = residentWorldspace.flatMap(ranges.range(editorID:))
        search.isInSearchedCells = { key in
            isInRange(loaded[key], residentRange)
        }
        let persistent = search.persistent
        search.isInSearchedCellsOutside = { key in
            isInRange(
                persistent?[key],
                persistentWorlds[key].flatMap { ranges.byWorldspace[$0] }
            )
        }
    }

    /// With no range or no position the reference is not limited.
    private static func isInRange(
        _ entry: RuntimeReferenceEntry?, _ range: WorldspaceCellRange?
    ) -> Bool {
        guard
            let range,
            let position = entry?.placedReference?.placement.position
            ?? entry?.placedActor?.placement.position
        else { return true }
        return range.contains(position)
    }
}

/// The searched references outside the loaded area. The persistent references and the
/// worldspace ranges come from the load order, so the list is built once per session.
@MainActor
final class SearchedOutside {
    private var built: [ReferenceKey]?

    func keys(of search: QuestReferenceSearch) -> [ReferenceKey]? {
        if let built {
            return built
        }
        built = search.outsideLoadedArea()?.searchedReferences()
        return built
    }
}

/// What references of plugins after the master files change in the ref type lists. It changes
/// only with the load order, so it is read once per session.
@MainActor
final class SpecialReferenceChanges {
    private var found: [SpecialReferenceChange]?

    func changes(in lookup: PlacedRecordLookup?) -> [SpecialReferenceChange] {
        if let found {
            return found
        }
        found = lookup?.specialReferenceChanges()
        return found ?? []
    }
}

/// The dead actors and bases of the store, kept until a death, a reset, or a script state
/// changes, because the search of every quest asks for them.
@MainActor
final class SavedDeaths {
    private static let kinds = [
        ActorDeathState.componentKind, PlacedTemporaryBase.componentKind,
        ScriptedReferenceState.componentKind
    ]

    private let bases: [ReferenceKey: ReferenceKey]
    private var revision: UInt64?
    private var actors: Set<ReferenceKey> = []
    private var deadBases: Set<ReferenceKey> = []

    /// `bases` holds the base of each actor of the load order.
    init(bases: [ReferenceKey: ReferenceKey]) {
        self.bases = bases
    }

    func apply(to search: inout QuestReferenceSearch, in store: WorldStateStore) {
        let now = store.revision(of: Self.kinds)
        if revision != now {
            revision = now
            actors = StoryWorldAdapter.savedDead(in: store)
            deadBases = StoryWorldAdapter.SceneAndDeathReads.deadBases(in: store) { bases[$0] }
        }
        search.savedDead = actors
        search.deadBases = deadBases
    }
}

/// What the load order says about references that no loaded cell holds. Built once per
/// session.
nonisolated struct OutsideMemory: Sendable {
    /// Stand-ins for the unique actors that only the location lists know.
    let listedActors: RuntimeReferenceIndex
    /// The location whose list holds each of them.
    let listedActorLocations: [ReferenceKey: ResolvedFormID]
    /// The base of each persistent or listed actor.
    let actorBases: [ReferenceKey: ReferenceKey]
    private let placements: [ReferenceKey: PersistentPlacement]
    private let cells: LocationCellMap
    private let locations: LocationStore

    init(locations: LocationStore) {
        let placements = Dictionary(
            locations.persistentPlacements.map { ($0.key, $0) },
            uniquingKeysWith: { _, last in last }
        )
        let listed = locations.listedUniqueActors.filter { placements[$0.reference] == nil }
        let place = PlacedReference.Placement(position: .zero, rotation: .zero)
        listedActors = RuntimeReferenceIndex(entries: listed.map { actor in
            RuntimeReferenceEntry(
                key: actor.reference, formID: actor.rawReference, isPersistent: false,
                record: .actor(PlacedActor(
                    spawnedBase: actor.rawBase, placement: place, scale: 1,
                    formID: actor.rawReference
                ))
            )
        })
        listedActorLocations = Dictionary(
            listed.map { ($0.reference, $0.location) }, uniquingKeysWith: { first, _ in first }
        )
        actorBases = placements.compactMapValues(\.actorBase).merging(
            listed.map { ($0.reference, $0.base) }, uniquingKeysWith: { placed, _ in placed }
        )
        self.placements = placements
        cells = LocationCellMap(store: locations)
        self.locations = locations
    }

    /// Gives `search` the references that no loaded cell holds.
    @MainActor
    func apply(to search: inout QuestReferenceSearch, in store: WorldStateStore) {
        search.listedActors = listedActors
        search.listedActorBases = actorBases
        search.listedActorLocations = listedActorLocations
        search.locationOutside = { location(of: $0, in: store) }
        search.markerPosition = { markerPosition(of: $0, in: store) }
    }

    /// Outdoors the location at the reference's present position, else that of the worldspace
    /// or of its encounter zone, else the reference's own `XLCN`
    /// (docs/skyrim/quests/alias-fills.md#location-of-a-reference-alias).
    @MainActor
    func location(of key: ReferenceKey, in store: WorldStateStore) -> ResolvedFormID? {
        guard let placement = placements[key] else { return nil }
        guard let worldspace = worldspace(of: placement, in: store) else {
            return placement.location
        }
        let cell = CellCoordinate(containing: position(of: placement, in: store))
        return cells.location(worldspace: worldspace, x: cell.x, y: cell.y)
            ?? locations.worldspaceLocations[worldspace]
            ?? locations.worldspaceZoneLocations[worldspace] ?? placement.location
    }

    /// Where the world map marker of a location stands now.
    @MainActor
    func markerPosition(
        of location: ResolvedFormID, in store: WorldStateStore
    ) -> SIMD3<Float>? {
        locations.worldMarker(of: location).flatMap { placements[$0] }
            .map { position(of: $0, in: store) }
    }

    @MainActor
    private func position(
        of placement: PersistentPlacement, in store: WorldStateStore
    ) -> SIMD3<Float> {
        store.component(ReferenceTransformOverride.self, for: placement.key)?
            .placement.position ?? placement.position
    }

    /// The worldspace the reference is in after its moves; nil in an interior.
    @MainActor
    private func worldspace(
        of placement: PersistentPlacement, in store: WorldStateStore
    ) -> ResolvedFormID? {
        guard let moved = store.component(ReferenceRelocation.self, for: placement.key) else {
            return placement.worldspace
        }
        guard case .exterior = moved.location else { return nil }
        guard let name = moved.worldspace else { return placement.worldspace }
        return locations.worldspaceCellRanges.worldspace(editorID: name)
    }
}

extension StoryWorldAdapter {
    /// What a created reference of `base` is: the base, or for a leveled item the first
    /// result of one roll at the player's level. Nil when the roll is empty.
    func firstRoll(of base: FormID) -> FormID? {
        guard let runtime = game.inventory.runtime else { return base }
        let baselines = runtime.inventory.baselines
        guard baselines.isLeveled(base) else { return base }
        let roll = runtime.inventory.roll(of: runtime.player)
            .redrawn(at: game.worldState.nextJournalSequence)
        return baselines.ownedStacks(base, count: 1, request: roll.request, seed: roll.seed)
            .first?.stack.item
    }
}
