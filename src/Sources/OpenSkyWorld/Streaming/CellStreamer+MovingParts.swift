// Where the moving parts of a door, a graph object, or a cart are now, so that a stuck arrow
// can follow them. See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import OpenSkyActorPresentation
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
public import simd

extension CellStreamer.CollisionSteps {
    /// The moving part of `reference` nearest `point`, such as one leaf of a door. Nil when a
    /// fixed part is nearer, and for an object without parts.
    public func movingPart(of reference: FormID, near point: SIMD3<Float>) -> Int? {
        movingCollision(of: reference)?.leaf(
            near: point, leafDeltas: streamer.sequenceDoorLeaves[reference.rawValue]
        )
    }

    /// Where a moving part of `reference`, or a cart, is now. Nil for any other object.
    public func movingPose(of reference: FormID, part: Int?) -> float4x4? {
        if let pose = streamer.npcMovementState.vehiclePoses[reference] {
            return pose
        }
        guard let part, let collision = movingCollision(of: reference) else { return nil }
        return collision.pose(
            ofLeaf: part, leafDeltas: streamer.sequenceDoorLeaves[reference.rawValue]
        )
    }

    private func movingCollision(of reference: FormID) -> CellDoorCollision? {
        let collisions = streamer.interiorScene.map(\.doorCollision)
            ?? streamer.composition.cells.values.flatMap(\.doorCollision)
        return collisions.first { $0.reference == reference }
    }
}
