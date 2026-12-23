// Trigger-volume occupancy and edge events for the player and every loaded actor, each by
// its own body. Once per rendered frame, not per physics substep
// (docs/skyrim/physics/trigger-volumes.md#the-games-test).

public import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldState

extension CellStreamer.TriggerSteps {
    /// Registers `triggerLog` in the readout step, from `init`.
    ///
    /// The readout log is an ordinary subscriber, exactly like the Papyrus
    /// bridge, so nothing in `updateTriggerOccupancy` knows a readout exists.
    /// Weak, because the schedule this streamer owns would otherwise retain it
    /// back.
    func registerTriggerLog() {
        streamer.events.onTriggerTransition.register(.readout) { [weak streamer] event in
            guard let streamer else { return }
            streamer.doorState.triggerLog.record(
                event,
                formID: streamer.residents.referenceEntry(key: event.reference)?.formID
            )
        }
    }

    /// The trigger volumes of the loaded scene: the interior alone, else every resident cell.
    private var loadedTriggerSets: [TriggerVolumeSet] {
        if let interiorScene = streamer.interiorScene {
            return [interiorScene.triggerVolumes]
        }
        return streamer.composition.residentTriggers
    }

    /// The volumes `body` meets, in load order.
    func triggerVolumes(touching body: TriggerBody) -> [TriggerVolume] {
        loadedTriggerSets.flatMap { $0.candidates(overlapping: body.searchBounds) }
            .filter { body.intersects($0) }
    }

    /// One frame of the trigger test for the player and every loaded actor, each by its own
    /// body where it stands now, so a volume it only crossed sends nothing. A nil player state
    /// (fly mode) keeps the player where it was, so switching modes inside a volume fakes no
    /// leave. Each volume then sends at most one queued event.
    func updateTriggerOccupancy(_ state: PlayerCapsuleState?) {
        let loaded = Set(loadedTriggerSets.flatMap(\.volumes).map(\.reference))
        var inside: [ReferenceKey: Set<ReferenceKey>] = [:]
        if let state {
            let body = TriggerBody.upright(state.capsule, feet: state.feetPosition)
                .planning(state.plannedVelocity)
            for volume in triggerVolumes(touching: body) {
                inside[volume.reference, default: []].insert(.player)
            }
        } else {
            for volume in streamer.doorState.occupiedTriggers {
                inside[volume, default: []].insert(.player)
            }
        }
        let movers = streamer.actors.movers
        for actor in streamer.npcMovementState.triggerActors?() ?? [] where actor.key != .player {
            for volume in triggerVolumes(touching: movers.triggerBody(of: actor)) {
                inside[volume.reference, default: []].insert(actor.key)
            }
        }
        streamer.doorState.triggerOccupancy.forget(keeping: loaded)
        let events = streamer.doorState.triggerOccupancy.update(checked: loaded, inside: inside)
        for event in events {
            streamer.events.onTriggerTransition(event)
        }
    }

    /// Sends every queued event of the volumes this scene authored, then a leave for each
    /// occupant, before the scene's script instances are retired.
    ///
    /// Called from `emitCellDetached(_:)`, which is the single funnel every
    /// unload path goes through — grid eviction, a coverage-transition drop,
    /// and a door transition replacing the previous scene.
    public func releaseTriggers(in scene: CellScene) {
        let owned = Set(scene.triggerVolumes.volumes.map(\.reference))
        guard !owned.isEmpty else { return }
        for event in streamer.doorState.triggerOccupancy.release(owned) {
            streamer.events.onTriggerTransition(event)
        }
    }
}

extension CellStreamer {
    public var triggerEdgeLines: [String] {
        doorState.triggerLog.lines
    }
}
