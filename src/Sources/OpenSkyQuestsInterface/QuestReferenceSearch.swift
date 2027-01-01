import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState
import simd

/// The loaded world one alias fill pass searches. Built once per quest start.
nonisolated public struct QuestReferenceSearch: Sendable {
    /// Every loaded reference.
    public var references: RuntimeReferenceIndex
    /// The player's feet, which "Closest" measures from.
    public var origin: SIMD3<Float>?
    /// The context the match conditions read; the filler sets subject and quest.
    public var context: ConditionContext
    public var dead: Set<ReferenceKey>
    /// Read only for the candidates a match tests, so a search walks no references.
    /// Conditions and searches run on the main actor, as the whole simulation does.
    public var isDisabled: @MainActor @Sendable (ReferenceKey) -> Bool
    /// Every persistent reference of the load order, loaded or not. A match search not
    /// limited to the loaded area reads it after a loaded miss.
    public var persistent: RuntimeReferenceIndex?
    /// Every actor the saved state marks dead, loaded or not.
    public var savedDead: Set<ReferenceKey> = []
    /// The NPC bases whose dead count is not 0.
    public var deadBases: Set<ReferenceKey> = []
    /// Stand-ins for the unique actors that the location lists name and no cell in memory
    /// holds, the persistent ones left out.
    public var listedActors: RuntimeReferenceIndex?
    /// The base of each reference in `listedActors`.
    public var listedActorBases: [ReferenceKey: ReferenceKey] = [:]
    /// The location whose list holds each reference in `listedActors`.
    public var listedActorLocations: [ReferenceKey: ResolvedFormID] = [:]
    public var isDisabledOutsideMemory: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in false }
    /// The location of a persistent reference whose cell is not loaded.
    public var locationOutside: @MainActor @Sendable (ReferenceKey) -> ResolvedFormID? = { _ in
        nil
    }

    /// The object that a created reference gets: the first roll of a leveled item, nil for
    /// an empty roll, or the base itself.
    public var rolledObject: @MainActor @Sendable (FormID) -> FormID? = { $0 }
    /// The saved and plugin enable state of a reference outside the loaded area.
    public var isDisabledOutside: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in false }
    public var isDeleted: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in false }
    public var isDestroyed: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in false }
    /// Whether a location is cleared now.
    public var isLocationCleared: @MainActor @Sendable (ResolvedFormID) -> Bool = { _ in false }
    /// Whether the base of an actor in memory has the "Unique" flag.
    public var isUnique: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in true }
    /// Whether a dead or deleted actor in memory is due to respawn
    /// (docs/skyrim/quests/alias-search.md#an-actor-that-is-due-to-respawn).
    public var isDueToRespawn: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in false }
    /// The form of that rule for a dead entry of a location's ref type list.
    public var isListEntryDueToRespawn: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in
        false
    }

    /// Where the world map marker of a location stands; nil without one.
    public var markerPosition: @MainActor @Sendable (ResolvedFormID) -> SIMD3<Float>? = { _ in
        nil
    }

    /// What the references of plugins that are not masters change in the ref type lists.
    public var specialReferenceChanges: @MainActor @Sendable () -> [SpecialReferenceChange] = {
        []
    }

    /// Whether a reference stands in a cell the search walks: in an interior, or inside its
    /// worldspace's cell range
    /// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).
    public var isInSearchedCells: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in true }
    /// The same test for a reference outside the loaded area.
    public var isInSearchedCellsOutside: @MainActor @Sendable (ReferenceKey) -> Bool = { _ in
        true
    }

    /// `searchedReferences()` of `outsideLoadedArea()`, when the caller built it ahead. It
    /// changes only with the load order, so a session builds it once.
    public var searchedOutside: [ReferenceKey]?
    private var searched: [ReferenceKey]?

    /// True for the search `listedOutsideMemory()` returns.
    public private(set) var isOutsideMemory = false

    public init(
        references: RuntimeReferenceIndex,
        origin: SIMD3<Float>?,
        context: ConditionContext,
        dead: Set<ReferenceKey> = [],
        isDisabled: @escaping @MainActor @Sendable (ReferenceKey) -> Bool = { _ in false }
    ) {
        self.references = references
        self.origin = origin
        self.context = context
        self.dead = dead
        self.isDisabled = isDisabled
    }

    /// The same search over the persistent references outside the loaded area, or nil
    /// without a persistent index. Dead and disabled come from the saved state there.
    public func outsideLoadedArea() -> QuestReferenceSearch? {
        guard let persistent else { return nil }
        var outside = self
        outside.references = persistent
        outside.context.references = persistent
        outside.dead = savedDead
        outside.isDisabled = isDisabledOutside
        outside.isInSearchedCells = isInSearchedCellsOutside
        outside.persistent = nil
        outside.listedActors = nil
        outside.searched = searchedOutside
        return outside
    }

    /// The same search over the unique actors that only the location lists know, or nil
    /// without those lists.
    public func listedOutsideMemory() -> QuestReferenceSearch? {
        guard let listedActors else { return nil }
        var outside = self
        let loaded = references
        outside.references = listedActors
        outside.context.references = listedActors
        outside.isDisabled = isDisabledOutsideMemory
        outside.isInSearchedCells = { loaded[$0] == nil }
        outside.persistent = nil
        outside.searched = nil
        outside.listedActors = nil
        outside.isOutsideMemory = true
        return outside
    }

    /// Dead for an alias fill. A stand-in counts as dead while the dead count of its base
    /// is not 0.
    public func countsAsDead(_ key: ReferenceKey) -> Bool {
        guard isOutsideMemory else { return dead.contains(key) }
        return listedActorBases[key].map(deadBases.contains) ?? false
    }

    /// Where a reference is: the player's own location, the one of its loaded cell, or the
    /// one its place outside gives.
    public func location(of key: ReferenceKey) -> ResolvedFormID? {
        if key == .player || references[key] != nil {
            return context.data.currentLocation(of: key)
        }
        return MainActor.assumeIsolated { locationOutside(key) }
    }

    public func rolls(_ base: FormID) -> FormID? {
        MainActor.assumeIsolated { rolledObject(base) }
    }

    /// The one loaded actor placed from `base` by the base's own plugin, or nil with
    /// none or several. A unique actor placed as a temporary reference is in no
    /// persistent index, so only the loaded cells know it.
    public func loadedActor(ofBase base: ReferenceKey) -> ReferenceKey? {
        guard case let .plugin(plugin, objectID) = base else { return nil }
        let found = references.sortedEntries().filter { entry in
            guard
                let actor = entry.placedActor, case let .plugin(name, _) = entry.key
            else { return false }
            return name == plugin && actor.base.rawValue & Self.objectIDMask == objectID
        }
        return found.count == 1 ? found[0].key : nil
    }

    /// The low 24 bits of a FormID, without the plugin index.
    private static let objectIDMask: UInt32 = 0x00FF_FFFF

    public func deletes(_ key: ReferenceKey) -> Bool {
        MainActor.assumeIsolated { isDeleted(key) }
    }

    public func clears(_ location: ResolvedFormID) -> Bool {
        MainActor.assumeIsolated { isLocationCleared(location) }
    }

    public func destroys(_ key: ReferenceKey) -> Bool {
        MainActor.assumeIsolated { isDestroyed(key) }
    }

    /// Dead or disabled for a reference that may be loaded or not.
    public func state(of key: ReferenceKey) -> (isDead: Bool, isDisabled: Bool) {
        if references[key] != nil {
            return (countsAsDead(key), disables(key))
        }
        if let outside = outsideLoadedArea(), outside.references[key] != nil {
            return (outside.countsAsDead(key), outside.disables(key))
        }
        guard let listed = listedOutsideMemory() else { return (false, false) }
        return (listed.countsAsDead(key), listed.disables(key))
    }

    /// The same for an entry of a location's ref type list. One that is not in memory is dead
    /// when the save marks it dead, and not by the dead count of its base.
    public func listEntryState(of key: ReferenceKey) -> (isDead: Bool, isDisabled: Bool) {
        MainActor.assumeIsolated {
            var state = state(of: key)
            if !isInMemory(key) {
                state = (savedDead.contains(key), isDisabledOutsideMemory(key))
            }
            return (state.isDead && !isListEntryDueToRespawn(key), state.isDisabled)
        }
    }

    /// Whether the reference is loaded or persistent.
    public func isInMemory(_ key: ReferenceKey) -> Bool {
        references[key] != nil || persistent?[key] != nil
    }

    /// The ref type list changes of the references in memory.
    public func listChangesInMemory() -> [SpecialReferenceChange] {
        MainActor.assumeIsolated { specialReferenceChanges() }
            .filter { $0.isPersistent || references[$0.reference] != nil }
    }

    public func hasUniqueBase(_ key: ReferenceKey) -> Bool {
        MainActor.assumeIsolated { isUnique(key) }
    }

    public func respawnIsDue(_ key: ReferenceKey) -> Bool {
        MainActor.assumeIsolated { isDueToRespawn(key) }
    }

    public func marker(of location: ResolvedFormID) -> SIMD3<Float>? {
        MainActor.assumeIsolated { markerPosition(location) }
    }

    /// The references of the cells the search walks, in key order.
    public func searchedReferences() -> [ReferenceKey] {
        searched ?? MainActor.assumeIsolated { references.sortedKeys().filter(isInSearchedCells) }
    }

    public func disables(_ key: ReferenceKey) -> Bool {
        MainActor.assumeIsolated { isDisabled(key) }
    }

    /// The loaded references whose untagged linked ref (`XLKR`) is `parent`, as the
    /// "Linked Ref Child" near type asks.
    public func linkedChildren(of parent: ReferenceKey) -> [ReferenceKey] {
        references.sortedEntries().filter { entry in
            let link = entry.placedReference?.linkedReference()
                ?? entry.placedActor?.details.linkedReferences.first { $0.keyword == nil }?.ref
            return link.flatMap { references.entry(for: $0)?.key } == parent
        }.map(\.key)
    }

    package func position(of key: ReferenceKey) -> SIMD3<Float>? {
        guard let entry = references[key] else { return nil }
        return entry.placedReference?.placement.position ?? entry.placedActor?.placement.position
    }
}
