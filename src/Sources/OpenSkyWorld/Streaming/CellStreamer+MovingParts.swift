// Where the moving parts of a door, a graph object, or a cart are now, so that a stuck arrow
// can follow them. See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import OpenSkyActorPresentation
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyPhysics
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

    /// The references whose bodies can hit as a trap, in order.
    public var trapReferences: [FormID] {
        let placed = trapScenes.flatMap { $0.trapBodies.map(\.reference) }
        let loose = streamer.dynamicBodies.referenceBodies
            .filter { TrapBody.layers.contains($0.definition.collisionLayer & 0x7F) }
            .map(\.reference)
        return Set(placed + loose).sorted { $0.rawValue < $1.rawValue }
    }

    /// The bodies of `reference` that can hit, where they are now. A simulated body is at -1.
    public func trapBodies(of reference: FormID) -> [Int: TrapBody] {
        let deltas = streamer.sequenceDoorLeaves[reference.rawValue]
        let scripted = streamer.npcMovementState.scriptedMoves[reference]
        var bodies: [Int: TrapBody] = [:]
        for body in trapScenes.lazy.flatMap(\.trapBodies) where body.reference == reference {
            bodies[body.index] = body.posed(
                leafDeltas: deltas, scripted: scripted, parentMove: parentMove(of: reference)
            )
        }
        bodies[-1] = streamer.dynamicBodies.referenceBodies
            .first { $0.reference == reference }?.trapBody
        return bodies
    }

    private var trapScenes: [CellScene] {
        streamer.interiorScene.map { [$0] } ?? Array(streamer.composition.cells.values)
    }

    private func parentMove(of child: FormID) -> float4x4? {
        let parent = trapScenes.lazy.flatMap(\.doorCollision).first { $0.children.contains(child) }
        return parent.flatMap {
            $0.childMove(
                of: child, leafDeltas: streamer.sequenceDoorLeaves[$0.reference.rawValue]
            )
        }
    }

    private func movingCollision(of reference: FormID) -> CellDoorCollision? {
        let collisions = streamer.interiorScene.map(\.doorCollision)
            ?? streamer.composition.cells.values.flatMap(\.doorCollision)
        return collisions.first { $0.reference == reference }
    }
}
