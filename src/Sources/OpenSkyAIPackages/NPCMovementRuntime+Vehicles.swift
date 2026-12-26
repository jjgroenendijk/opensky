// A cart shoves a standing actor ahead of it
// (docs/skyrim/physics/character-contacts.md#contact-with-other-moving-bodies).

import OpenSkyFormatsESM
import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMovementRuntime {
    /// Puts a standing actor that a vehicle reached on a slide, which moves it out of the
    /// vehicle's way. `vehicles` finds the vehicles' shapes. False for an actor that moves
    /// already, because its own steps meet the vehicle.
    @discardableResult
    public mutating func makeWay(
        _ start: NPCFaceStart, shape: ActorBodyShape,
        configuration: PlayerMovementConfiguration, vehicles: WalkController.CollisionQuery
    ) -> Bool {
        let actor = start.actor
        guard ridden[actor] == nil, movers[actor] == nil, slides[actor] == nil else {
            return false
        }
        let settled = facings[actor]?.readout ?? parked[actor]?.readout
        let body = NPCKnockbackSlide(
            start: start, feetPosition: settled?.feetPosition ?? start.placement.position,
            yaw: settled?.yaw ?? NPCYawMath.yaw(fromHeading: start.placement.rotation.z),
            configuration: configuration, shape: shape
        )
        guard body.controller.overlaps(yaw: body.yaw, query: vehicles) else { return false }
        beginSlide(start, configuration: configuration, shape: shape)
        return true
    }
}
