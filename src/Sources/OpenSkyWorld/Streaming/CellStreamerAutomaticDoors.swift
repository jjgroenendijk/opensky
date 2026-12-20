// Automatic doors react to the player's distance crossing `fAutoDoorDisplayDistance` and
// `fAutoDoorActivateDistance` (docs/skyrim/world/doors.md#automatic-doors).

import Foundation
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

extension CellStreamer.TransitionSteps {
    /// Measures each loaded automatic door against last frame's distance. Coming in past
    /// 700 units shows its To line, past 350 uses it, and going out clears the line.
    func updateAutomaticDoors(feet: SIMD3<Float>?) {
        let state = streamer.doorState
        guard let feet else {
            streamer.doorState.automaticDoorDistances = [:]
            streamer.doorState.shownAutomaticDoor = nil
            return
        }
        let doors = streamer.residents.residentScenes.flatMap { scene in
            scene.interactions.values.filter { $0.isAutomaticDoor && !$0.isInaccessibleDoor }
        }.sorted { $0.reference.rawValue < $1.reference.rawValue }
        var distances: [FormID: Float] = [:]
        var used: PlacedInteraction?
        for door in doors {
            let distance = simd_distance(door.position, feet)
            distances[door.reference] = distance
            let crossing = AutomaticDoorCrossing.between(
                state.automaticDoorDistances[door.reference], distance, settings: state.doors
            )
            guard streamer.transitionInFlight == nil, !state.automaticDoorsLocked else { continue }
            if crossing.leaves, streamer.doorState.shownAutomaticDoor == door.reference {
                streamer.doorState.shownAutomaticDoor = nil
            }
            if crossing.entersDisplay {
                streamer.doorState.shownAutomaticDoor = door.reference
            }
            if crossing.entersActivate, used == nil {
                used = door
            }
        }
        streamer.doorState.automaticDoorDistances = distances
        guard let used else { return }
        streamer.doorState.shownAutomaticDoor = nil
        streamer.residents.activate(InteractionTarget(
            interaction: used,
            hitPosition: feet,
            distance: 0
        ))
    }

    /// The automatic door whose To line shows, as a target the HUD names.
    func shownAutomaticDoor() -> InteractionTarget? {
        guard let reference = streamer.doorState.shownAutomaticDoor else { return nil }
        let door = streamer.residents.residentScenes.lazy.compactMap {
            $0.interactions[reference]
        }.first
        return door.map {
            InteractionTarget(interaction: $0, hitPosition: $0.position, distance: 0)
        }
    }
}
