// Which actors but the player changed location since the last frame, loaded or not
// (docs/skyrim/scripting/papyrus-world.md#change-of-location).

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// One `OnLocationChange` of an actor. A nil location is the wilderness.
nonisolated struct ActorLocationChange: Equatable {
    let actor: ReferenceKey
    let old: ResolvedFormID?
    let new: ResolvedFormID?
}

@MainActor
final class ActorLocationWatch {
    /// The last known location of each actor. The first one is only recorded.
    private var known: [ReferenceKey: ResolvedFormID?] = [:]
    /// Actors sent to another cell whose change is not reported yet, with its location.
    private var moved: [ReferenceKey: ResolvedFormID?] = [:]
    /// The first journal entry not read; nil before the first frame.
    private var cursor: UInt64?

    /// Forgets every place, so a load is not read as moves.
    func reset(bridge: PapyrusWorldStateBridge?) {
        known = [:]
        moved = [:]
        cursor = bridge?.worldState.nextJournalSequence
        bridge?.runState.teleportedActors = []
    }

    func changes(in world: any ScriptWorld, bridge: PapyrusWorldStateBridge?)
        -> [ActorLocationChange]
    {
        if let bridge {
            readMoves(in: world, bridge: bridge)
        }
        let loaded = world.actorLocations()
        var changes: [ActorLocationChange] = []
        for (actor, location) in loaded {
            changes += note(actor, at: location, bridge: bridge)
        }
        if let bridge {
            for (actor, target) in moved {
                changes += settle(actor, at: target, loaded: loaded, bridge: bridge)
            }
        }
        return changes.sorted { $0.actor < $1.actor }
    }

    /// The place before the first move of an actor nobody saw yet is its known location.
    private func readMoves(in world: any ScriptWorld, bridge: PapyrusWorldStateBridge) {
        let next = bridge.worldState.nextJournalSequence
        defer { cursor = next }
        guard let cursor, cursor < next else { return }
        var movers: Set<ReferenceKey> = []
        for entry in bridge.worldState.journalEntries(since: cursor)
            where entry.kind == .relocation && bridge.isNonPlayerActor(entry.key)
        {
            movers.insert(entry.key)
            guard known[entry.key] == nil else { continue }
            let plugin = bridge.ports.references?.pluginPlacement(of: entry.key)
            let spawn = bridge.worldState.component(ReferenceSpawnState.self, for: entry.key)
            let old = entry.oldValue?.value(as: ReferenceRelocation.self)
                ?? plugin.map { ReferenceRelocation(location: $0.home, worldspace: $0.worldspace) }
                ?? spawn
                .map { ReferenceRelocation(location: $0.location, worldspace: $0.worldspace) }
            guard
                let old,
                case let .some(location) = world.location(
                    ofCell: old.location, worldspace: old.worldspace
                )
            else { continue }
            known[entry.key] = .some(location)
        }
        for actor in movers {
            readTarget(of: actor, in: world, bridge: bridge)
        }
    }

    private func readTarget(
        of actor: ReferenceKey, in world: any ScriptWorld, bridge: PapyrusWorldStateBridge
    ) {
        let target = bridge.placement(of: actor).flatMap { place in
            place.location.flatMap { world.location(ofCell: $0, worldspace: place.worldspace) }
        }
        guard case let .some(location) = target else {
            finish(actor, bridge: bridge)
            return
        }
        moved.updateValue(location, forKey: actor)
    }

    /// A loaded actor can stand at the old place for some frames after the move, and its own
    /// position reports the change. An unloaded one is where the move put it.
    private func settle(
        _ actor: ReferenceKey, at location: ResolvedFormID?,
        loaded: [ReferenceKey: ResolvedFormID?], bridge: PapyrusWorldStateBridge
    ) -> [ActorLocationChange] {
        let changes = loaded[actor] == nil ? note(actor, at: location, bridge: bridge) : []
        if known[actor] == .some(location) {
            finish(actor, bridge: bridge)
        }
        return changes
    }

    private func note(
        _ actor: ReferenceKey, at location: ResolvedFormID?, bridge: PapyrusWorldStateBridge?
    ) -> [ActorLocationChange] {
        let last = known.updateValue(location, forKey: actor)
        guard case let .some(old) = last, old != location else { return [] }
        let change = ActorLocationChange(actor: actor, old: old, new: location)
        let isTeleport = bridge?.runState.teleportedActors.contains(actor) == true
        return Array(repeating: change, count: isTeleport ? 2 : 1)
    }

    private func finish(_ actor: ReferenceKey, bridge: PapyrusWorldStateBridge) {
        moved.removeValue(forKey: actor)
        bridge.runState.teleportedActors.remove(actor)
    }
}
