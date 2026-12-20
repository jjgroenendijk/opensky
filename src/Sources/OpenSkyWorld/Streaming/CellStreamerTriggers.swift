// Trigger-volume occupancy and edge events for the player and every loaded actor, each by
// its own body. Once per rendered frame, not per physics substep
// (docs/skyrim/physics/trigger-volumes.md#the-games-test).

public import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyWorldState
import simd

extension CellStreamer.TriggerSteps {
    /// Longest teleport, in capsule radii, that is still sampled for volumes
    /// crossed on the way. Past this the sweep samples evenly at coarser
    /// spacing, so a very long jump stays O(1) rather than O(distance).
    static let maximumTriggerSweepSamples = 16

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

    /// Trigger volumes an upright capsule meets right now. An interior scene replaces the
    /// exterior composition, so it answers alone.
    public func triggerVolumes(intersecting state: PlayerCapsuleState) -> [TriggerVolume] {
        triggerVolumes(touching: .upright(state.capsule, feet: state.feetPosition))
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
    /// body. A nil player state (fly mode) keeps the player where it was, so switching modes
    /// inside a volume fakes no leave. Each volume then sends at most one queued event.
    func updateTriggerOccupancy(_ state: PlayerCapsuleState?) {
        let loaded = Set(loadedTriggerSets.flatMap(\.volumes).map(\.reference))
        var inside: [ReferenceKey: Set<ReferenceKey>] = [:]
        var crossed: [ReferenceKey: Set<ReferenceKey>] = [:]
        if let state {
            let previous = streamer.doorState.lastTriggerFeetPosition ?? state.feetPosition
            streamer.doorState.lastTriggerFeetPosition = state.feetPosition
            for volume in triggerVolumes(touching: .upright(
                state.capsule,
                feet: state.feetPosition
            )) {
                inside[volume.reference, default: []].insert(.player)
            }
            for sample in Self.sweepSamples(
                from: previous, to: state.feetPosition, radius: state.capsule.radius
            ) {
                for volume in triggerVolumes(touching: .upright(state.capsule, feet: sample)) {
                    crossed[volume.reference, default: []].insert(.player)
                }
            }
        } else {
            streamer.doorState.lastTriggerFeetPosition = nil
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
        let events = streamer.doorState.triggerOccupancy.update(
            checked: loaded, inside: inside, crossed: crossed
        )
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

    /// Capsule poses between two frames' feet, about one radius apart, so a teleport
    /// cannot skip a volume. Endpoints excluded. A normal step gives no samples.
    static func sweepSamples(
        from origin: SIMD3<Float>,
        to destination: SIMD3<Float>,
        radius: Float
    ) -> [SIMD3<Float>] {
        let delta = destination - origin
        let distance = simd_length(delta)
        let spacing = max(radius, 1)
        guard distance.isFinite, distance > spacing else { return [] }
        let wanted = Int((distance / spacing).rounded(.up)) - 1
        let count = min(maximumTriggerSweepSamples, max(wanted, 0))
        guard count > 0 else { return [] }
        return (1 ... count).map {
            origin + delta * (Float($0) / Float(count + 1))
        }
    }
}

extension CellStreamer {
    public var triggerEdgeLines: [String] {
        doorState.triggerLog.lines
    }
}
