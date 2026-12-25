// The faction and relationship half of `PapyrusWorldStateBridge`, through
// `FactionRuntime` and `RelationshipRuntime`, reached by closures; without them
// every native refuses. The accessor seeds an actor's authored `SNAM` run before
// answering, as `derivedHostilityDecision(of:)` does.

import Foundation
import OpenSkyConditions
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.Factions {
    @discardableResult
    public func addToFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        // "If the Actor is already in the faction, this function does nothing." It asks
        // IsInFaction, which is false at rank -1, so a rank -1 listing rises to rank 0.
        guard (runtime.rank(of: actor, in: faction) ?? -1) < 0 else { return false }
        return runtime.join(actor, to: faction, rank: 0, in: bridge.cellLocation(of: actor))
    }

    @discardableResult
    public func removeFromFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        return runtime.leave(actor, from: faction, in: bridge.cellLocation(of: actor))
    }

    public func isInFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        return (runtime.rank(of: actor, in: faction) ?? -1) >= 0
    }

    public func factionRank(of actor: ReferenceKey, in faction: ReferenceKey) -> Int8?? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        return runtime.rank(of: actor, in: faction)
    }

    @discardableResult
    public func setFactionRank(
        _ rank: Int8,
        of actor: ReferenceKey,
        in faction: ReferenceKey
    ) -> Bool? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        // At -1 a member leaves, and any other actor only gets the listing.
        if rank == -1, runtime.rank(of: actor, in: faction) != nil {
            return endMembership(of: actor, in: faction, runtime: runtime)
        }
        return runtime.join(actor, to: faction, rank: rank, in: bridge.cellLocation(of: actor))
    }

    /// `RemoveFromFaction`, which also clears the crime faction when it is `faction`.
    /// - Returns: true when the actor was a member, or nil without a faction runtime.
    @discardableResult
    func dismiss(_ actor: ReferenceKey, from faction: ReferenceKey) -> Bool? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        clearCrimeFaction(of: actor, ifItIs: faction)
        guard runtime.rank(of: actor, in: faction) != nil else {
            runtime.join(actor, to: faction, rank: -1, in: bridge.cellLocation(of: actor))
            return false
        }
        return endMembership(of: actor, in: faction, runtime: runtime)
    }

    /// The end of a membership stays as a listing at rank -1. An actor with a Unique base,
    /// the player included, keeps no listing
    /// (docs/skyrim/scripting/papyrus-faction-natives.md#faction-ranks).
    private func endMembership(
        of actor: ReferenceKey, in faction: ReferenceKey, runtime: any FactionAccess
    ) -> Bool {
        guard let rank = runtime.rank(of: actor, in: faction), rank != -1 else { return false }
        let cell = bridge.cellLocation(of: actor)
        if
            actor != .player, bridge.isUnique(actor) == false,
            runtime.join(actor, to: faction, rank: -1, in: cell)
        {
            return true
        }
        return runtime.leave(actor, from: faction, in: cell)
    }

    /// A Unique actor loses the `CRIF` of its record, and any other actor only what a script
    /// set (docs/skyrim/scripting/papyrus-faction-natives.md#faction-ranks).
    private func clearCrimeFaction(of actor: ReferenceKey, ifItIs faction: ReferenceKey) {
        guard bridge.natives.faction.socialProfile(actor)?.crimeFaction == faction else { return }
        let isScripted = bridge.scriptedState(of: actor).form(ScriptedStateName.crimeFaction) != nil
        switch (bridge.isUnique(actor) == true, isScripted) {
        case (true, false):
            bridge.updateScriptedState(of: actor) {
                $0.setFlag(ScriptedStateName.noCrimeFaction, true)
            }
        case (false, true):
            bridge.updateScriptedState(of: actor) {
                $0.setForm(ScriptedStateName.crimeFaction, nil)
            }
        default:
            break
        }
    }

    /// Adds to a member's rank: a sum below 0 becomes 0, and one above 127 wraps in the rank
    /// byte. A rank that is already below 0 stays, and so does an actor that is no member.
    @discardableResult
    public func modFactionRank(
        _ delta: Int32,
        of actor: ReferenceKey,
        in faction: ReferenceKey
    ) -> Bool? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        guard let rank = runtime.rank(of: actor, in: faction), rank >= 0 else { return false }
        let moved = max(Int64(rank) + Int64(delta), 0)
        return runtime.join(
            actor,
            to: faction,
            rank: Int8(truncatingIfNeeded: moved),
            in: bridge.cellLocation(of: actor)
        )
    }

    /// Leaves every faction, including the authored ones the accessor seeds first.
    /// - Returns: how many memberships ended.
    @discardableResult
    func removeFromAllFactions(_ actor: ReferenceKey) -> Int? {
        guard let runtime = bridge.natives.faction.runtime(actor) else { return nil }
        let joined = bridge.worldState.component(ActorFactionState.self, for: actor)?
            .joinedFactions ?? []
        return joined.count { endMembership(of: actor, in: $0, runtime: runtime) }
    }

    public func relationshipRank(of actor: ReferenceKey, toward other: ReferenceKey) -> Int8?? {
        guard let runtime = bridge.natives.faction.relationships() else { return nil }
        return runtime.rank(of: actor, toward: other, bases: actorBaseIdentity)
    }

    @discardableResult
    public func setRelationshipRank(
        _ rank: Int8,
        of actor: ReferenceKey,
        toward other: ReferenceKey
    ) -> Bool? {
        guard let runtime = bridge.natives.faction.relationships() else { return nil }
        let old = runtime.rank(of: actor, toward: other, bases: actorBaseIdentity)
        let changed = runtime.setRank(
            rank,
            of: actor,
            toward: other,
            in: bridge.cellLocation(of: actor),
            targetCell: bridge.cellLocation(of: other)
        )
        // A pair no layer named counts as acquaintances (rank 0).
        if changed, old != rank {
            bridge.ports.story?.sendStoryEvent(
                .relationshipRank(actor, other, old: old ?? 0, new: rank), answer: nil
            )
        }
        return changed
    }

    public func factionReaction(of actor: ReferenceKey, toward other: ReferenceKey) -> Int? {
        guard let reaction = bridge.natives.faction.socialDecision(actor, other)?.factionReaction
        else { return nil }
        return ConditionFunctionsFaction.factionRelationValue(of: reaction)
    }

    public func isHostile(_ actor: ReferenceKey, toward other: ReferenceKey) -> Bool? {
        bridge.natives.faction.socialDecision(actor, other)?.isHostile
    }

    public func factionRelation(of faction: ReferenceKey, toward other: ReferenceKey) -> Int? {
        guard
            let relations = bridge.natives.faction.relationIndex(),
            let reaction = relations.reaction(of: faction, toward: other)
        else { return nil }
        return ConditionFunctionsFaction.factionRelationValue(of: reaction)
    }

    /// The `NPC_` identity a `RELA` record would name for one reference, which is
    /// what the record layer of a relationship lookup is keyed by. Nil for the
    /// player and for any actor no plugin describes.
    private var actorBaseIdentity: (ReferenceKey) -> ResolvedFormID? {
        { [weak bridge = bridge] key in bridge?.natives.faction.socialBase(key) }
    }
}

extension PapyrusWorldStateBridge.Factions: PapyrusWorldFactionBridge {}
