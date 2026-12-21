// A cell's lock list while its last listed actors set off out of the cell: each of them
// pursues an intruder who is not the cell's owner (docs/skyrim/world/locks.md#cell-lock-lists).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// The one interior whose lock list is active, and who pursues in it.
struct CellLockListPursuitState {
    var activeCell: FormID?
    var pursuers: Set<ReferenceKey> = []
    var sinceRetarget: Float = 0
    /// The interior whose list an owner lock ended. It stays off while the listed actors
    /// are still on the same way out.
    var endedByOwner: FormID?
}

@MainActor
struct CellLockListPursuit {
    /// A pursuer walks to where the intruder stands now this often.
    static let retargetSeconds: Float = 1

    let hosts: any AIWorldHosts

    func step(_ state: inout CellLockListPursuitState, seconds: Float) {
        let streamer = hosts.streamer
        defer { hosts.crime.isLockListActive = state.activeCell != nil }
        let ownerCells = OwnerLocks(hosts: hosts).take()
        guard
            let scene = streamer.interiorScene, case let .interior(cell)? = scene.location,
            let lookup = streamer.placedRecords
        else { return end(&state) }
        let actors = standingActors(in: scene, listed: lookup.lockListActors(ofCell: cell))
        if state.activeCell.map({ $0 != cell }) == true || actors.isEmpty {
            end(&state)
        }
        if state.activeCell == cell, ownerCells.contains(cell) {
            end(&state)
            state.endedByOwner = cell
        }
        guard !actors.isEmpty, activate(&state, cell: cell, actors: actors) else { return }
        state.sinceRetarget += seconds
        guard state.sinceRetarget >= Self.retargetSeconds else { return }
        state.sinceRetarget = 0
        pursuePlayer(actors, cell: cell, state: &state)
    }

    private func standingActors(
        in scene: any CellScenePort, listed: Set<FormID>
    ) -> [ReferenceKey] {
        guard !listed.isEmpty else { return [] }
        let world = hosts.worldState
        return scene.references.sortedActorEntries.filter { entry in
            entry.placedActor.map { listed.contains($0.base) } == true
                && world.resolvedState(for: entry).enableState.isEnabled
                && world.component(ActorDeathState.self, for: entry.key)?.isDead != true
        }.map(\.key)
    }

    /// Turns the list on when its actors leave. A list its owner ended stays off until
    /// they stop leaving.
    private func activate(
        _ state: inout CellLockListPursuitState, cell: FormID, actors: [ReferenceKey]
    ) -> Bool {
        guard state.activeCell == nil else { return true }
        let isLeaving = allLeaving(actors)
        if !isLeaving {
            state.endedByOwner = nil
        }
        guard isLeaving, state.endedByOwner != cell else { return false }
        state.activeCell = cell
        state.sinceRetarget = Self.retargetSeconds
        return true
    }

    /// The list turns on once every listed actor walks towards a door.
    private func allLeaving(_ actors: [ReferenceKey]) -> Bool {
        var leaving: [ReferenceKey: Bool] = [:]
        for readout in hosts.streamer.npcMovementReadouts() {
            leaving[readout.actor] = !readout.doorsAhead.isEmpty
        }
        return CellLockListRule.activates(listedLeaving: actors.map { leaving[$0] == true })
    }

    private func pursuePlayer(
        _ actors: [ReferenceKey], cell: FormID, state: inout CellLockListPursuitState
    ) {
        // The player is no resident actor, so the actor roster has no feet for it.
        guard let player = hosts.gameSession?.locomotion.status.feetPosition else { return }
        var intruder = CellLockListIntruder()
        intruder.isDown = hosts.worldState.component(ActorDeathState.self, for: .player)?.isDead
            == true
        intruder.isOwner = hosts.crime.isOwnerOrFriend(.player, ofInterior: cell)
        for actor in actors {
            let reaction = hosts.factions.reaction(of: actor, toward: .player)
            intruder.isAllyOrFriend = reaction.map { $0 <= .friend } ?? false
            guard CellLockListRule.pursues(intruder) else {
                release(actor, state: &state)
                continue
            }
            if !state.pursuers.contains(actor) {
                guard !hosts.actorWorld.isInCombat(actor) else { continue }
                hosts.packages.suspend(actor)
                state.pursuers.insert(actor)
            }
            _ = hosts.streamer.actors.moveActor(ActorMoveRequest(actor, to: player))
        }
    }

    private func release(_ actor: ReferenceKey, state: inout CellLockListPursuitState) {
        guard state.pursuers.remove(actor) != nil else { return }
        hosts.packages.resume(actor)
    }

    private func end(_ state: inout CellLockListPursuitState) {
        for actor in state.pursuers {
            hosts.packages.resume(actor)
        }
        state = CellLockListPursuitState()
    }
}
