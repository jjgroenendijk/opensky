// The place of an actor that is a ragdoll: it follows the root body
// (docs/skyrim/physics/ragdoll.md#where-a-ragdoll-is).

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellStreamer.ActorSteps {
    /// A dead actor takes no walk, no turn, and no push: only its body moves it.
    func isDead(_ actor: ReferenceKey) -> Bool {
        streamer.stateSource()[actor]?.component(ActorDeathState.self)?.isDead == true
    }

    /// A knocked-down actor keeps the hold that its fall took; a corpse stands in the open.
    /// The X and Y angles stay.
    public func followBody(
        of actor: ReferenceKey, to position: SIMD3<Float>, heading: Float, isAtRest: Bool
    ) {
        guard npcMovement.riddenHold(of: actor) == nil else {
            return steerRiddenActor(
                actor, to: position, yaw: NPCYawMath.yaw(fromHeading: heading)
            )
        }
        guard let entry = streamer.residents.referenceEntry(key: actor) else { return }
        // A walk that something started in the frame of the death would keep the old place.
        haltWithoutWrite(actor)
        npcMovement.endSlide(of: actor)
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        placeStandingActor(actor, at: ReferenceTransformOverride(
            position: position,
            rotation: SIMD3(standing.rotation.x, standing.rotation.y, heading),
            scale: standing.scale, tilt: standing.tilt
        ))
        streamer.npcMovementState.movingBodies.insert(actor)
        if isAtRest {
            persistBody(of: actor)
        }
    }

    func persistMovingBodies() {
        for actor in streamer.npcMovementState.movingBodies.sorted() {
            persistBody(of: actor)
        }
    }

    /// Writes the place, and moves the actor into the exterior cell its body lies in.
    private func persistBody(of actor: ReferenceKey) {
        streamer.npcMovementState.movingBodies.remove(actor)
        guard
            let home = streamer.residents.cellLocation(of: actor),
            let transform = npcMovement.transform(for: actor)
        else { return }
        let cell = switch home {
        case .exterior: CellSceneLocation.exterior(CellCoordinate(containing: transform.position))
        case .interior: home
        }
        movers.deliverRest(NPCMovementPersistence(
            actor: actor, transform: transform, cell: cell,
            reason: cell == home ? .halt : .cellHandoff
        ))
    }
}
