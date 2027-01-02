// Relationship ranks at runtime: the `RELA` records underneath, and what a
// script set on top. Writes go through `WorldStateStore.set`. The script
// override wins, and it is the only layer that can name the player, who has no
// `NPC_` base. Nothing here throws.
// See docs/skyrim/ai/hostility.md and docs/skyrim/formats/relationships.md.

import Foundation
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// Reads and writes relationship ranks on top of a `WorldStateStore`, with the
/// authored `RELA` records behind them.
@MainActor
public struct RelationshipRuntime: RelationshipAccess {
    /// Load-order RELA and ASTP lookup behind the authored layer.
    public let relationships: RelationshipStore

    private let worldState: WorldStateStore
    /// Hears the observer and the target of each `setRank`.
    private let rankSet: ((ReferenceKey, ReferenceKey) -> Void)?
    private let baseKeys: FactionBaseKeys?

    public init(
        store: WorldStateStore, relationships: RelationshipStore, baseKeys: FactionBaseKeys? = nil,
        rankSet: ((ReferenceKey, ReferenceKey) -> Void)? = nil
    ) {
        self.rankSet = rankSet
        self.baseKeys = baseKeys
        worldState = store
        self.relationships = relationships
    }

    // MARK: - Reading

    /// `key`'s scripted overrides, empty when nothing has ever written one.
    public func state(of key: ReferenceKey) -> ActorRelationshipState {
        worldState.component(ActorRelationshipState.self, for: recordKey(of: key))
            ?? ActorRelationshipState()
    }

    /// The base record of `key`, under which its ranks are stored and named.
    public func recordKey(of key: ReferenceKey) -> ReferenceKey {
        baseKeys?.relationshipKey(of: key) ?? key
    }

    /// The signed Creation Kit rank between two actors, "4: Lover ... -4:
    /// Archnemesis" (<https://ck.uesp.net/wiki/GetRelationshipRank_-_Actor>), or nil
    /// when neither layer names the pair. Nil is not 0 (Acquaintance). `bases` maps
    /// a reference to its `NPC_` identity, nil for the player.
    public func rank(
        of observer: ReferenceKey,
        toward target: ReferenceKey,
        bases: (ReferenceKey) -> ResolvedFormID?
    ) -> Int8? {
        if let override = storedRank(of: observer, toward: target) {
            return override
        }
        guard
            let mine = bases(observer),
            let theirs = bases(target),
            let signed = relationships.rank(between: mine, and: theirs)?.signedRank
        else { return nil }
        return Int8(clamping: signed)
    }

    /// The scripted rank alone, in either direction. Both directions are stored,
    /// so the second read is a fallback for a component written by an older
    /// build rather than a disagreement this one can produce.
    public func storedRank(of observer: ReferenceKey, toward target: ReferenceKey) -> Int8? {
        state(of: observer).rank(toward: recordKey(of: target))
            ?? state(of: target).rank(toward: recordKey(of: observer))
    }

    // MARK: - Writing

    /// Sets the rank between two actors in both components, as `SetRelationshipRank`
    /// does (<https://ck.uesp.net/wiki/SetRelationshipRank_-_Actor>). The pair is the two
    /// base records, so two actors with one base share a rank. An actor set against itself
    /// is refused.
    /// - Returns: true when stored state changed.
    @discardableResult
    public func setRank(
        _ rank: Int8,
        of observer: ReferenceKey,
        toward target: ReferenceKey,
        cells: (observer: CellSceneLocation?, target: CellSceneLocation?) = (nil, nil)
    ) -> Bool {
        guard observer != target else { return false }
        let mine = write(
            state(of: observer).setting(rank, toward: recordKey(of: target)),
            for: observer, in: cells.observer
        )
        let theirs = write(
            state(of: target).setting(rank, toward: recordKey(of: observer)),
            for: target, in: cells.target
        )
        rankSet?(observer, target)
        return mine || theirs
    }

    // MARK: - Private

    /// Stores `state`, dropping the whole component once it is empty so an actor
    /// with no overrides stops being dirty for this slot.
    @discardableResult
    private func write(
        _ state: ActorRelationshipState,
        for key: ReferenceKey,
        in cell: CellSceneLocation?
    ) -> Bool {
        guard state != self.state(of: key) else { return false }
        let record = recordKey(of: key)
        if state.isEmpty {
            worldState.reset(.relationships, for: record)
        } else {
            worldState.set(state, for: record, in: record == key ? cell : nil)
        }
        return true
    }
}
