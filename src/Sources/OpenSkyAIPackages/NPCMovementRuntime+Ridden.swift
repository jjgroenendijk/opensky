// Steering and releasing an actor something else moves: a mount the player rides or
// a dragon in flight (docs/skyrim/world/riding.md).

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
import OpenSkyWorldState

extension NPCMovementRuntime {
    /// Moves an actor something else steers, such as a ridden horse or a flying dragon.
    public mutating func steerRidden(
        _ actor: ReferenceKey, to feet: SIMD3<Float>, yaw: Float, cell: CellSceneLocation?,
        flightAngles: SIMD2<Float>? = nil
    ) {
        guard var hold = ridden[actor] else { return }
        let crossed = hold.move(to: feet, yaw: yaw, cell: cell, flightAngles: flightAngles)
        ridden[actor] = hold
        if crossed {
            onPersist?(hold.persistence(reason: .cellHandoff))
        }
    }

    /// Leans a ridden mount that walks. The next steer draws it.
    public mutating func tiltRidden(_ actor: ReferenceKey, to tilt: SIMD2<Float>) {
        ridden[actor]?.groundTilt = tilt
    }

    /// Parks a ridden actor where the player left it.
    @discardableResult
    public mutating func releaseRidden(_ actor: ReferenceKey) -> Bool {
        guard let hold = ridden.removeValue(forKey: actor) else { return false }
        parked[actor] = NPCParkedMovement(
            readout: hold.readout, transform: hold.transform, formID: hold.formID,
            scale: hold.scale, drawnPlacement: hold.authoredPlacement
        )
        // The walk of a fallen actor only waits, so nothing hears that it ended.
        onPersist?(hold.persistence(reason: fallen[actor] == nil ? .halt : .save))
        return true
    }

    func isRidden(_ actor: ReferenceKey) -> Bool {
        ridden[actor] != nil
    }

    public func riddenHold(of actor: ReferenceKey) -> NPCRiddenHold? {
        ridden[actor]
    }
}
