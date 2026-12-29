// How a walk follows a target that moves, and which way the face of a fighter points.
// See docs/skyrim/combat/moving-paths.md.

import OpenSkyCombatInterface
import simd

nonisolated enum CombatPathFollow {
    /// The path is searched again once the target will be this far from the last goal.
    static let movedDistance: Float = 32
    /// The seconds between two checks at `near` and at `far`; between them they grow with the
    /// squared distance.
    static let seconds = CombatSettingRange(0.25, 2.5)
    static let near: Float = 1024
    static let far: Float = 4096

    static func interval(at distance: Float) -> Float {
        let share = (distance * distance - near * near) / (far * far - near * near)
        return seconds.lerp(min(max(share, 0), 1))
    }

    static func follows(_ order: CombatMoveOrder) -> Bool {
        [.advance, .reposition, .chase, .stalk, .flank, .surround].contains(order.kind)
    }

    /// Tests the timer of `move`, and whether its target went far enough from the last goal.
    static func isDue(
        _ move: inout CombatMoveLoop.Move, _ clock: Float, _ inputs: CombatBehaviorInputs
    ) -> Bool {
        guard let followed = move.followed, move.isWalking, clock >= move.nextFollow
        else { return false }
        move.nextFollow = clock + interval(at: inputs.distance3D)
        return simd_distance(followed, inputs.targetAhead) > movedDistance
    }
}

nonisolated extension CombatMoveLoop {
    /// Within this distance, with the radii added, a fighter that closes in faces its target.
    static let faceDistance: Float = 768
    /// The wish of a melee weapon to face the target reaches this far past its own range. On a
    /// distant flank only the nearer one wins.
    static let weaponFaceDistance: Float = 512
    static let weaponFaceNearDistance: Float = 128

    /// Whether the fighter keeps its face on its target rather than on its way.
    func facesTarget(_ inputs: CombatBehaviorInputs) -> Bool {
        guard let move, move.isWalking else { return true }
        let distance = inputs.distance3D
        let greatest = inputs.distances.greatest
        switch move.kind {
        case .advance, .reposition, .chase, .stalk:
            return distance <= Self.faceDistance + inputs.distances.radii
        case .flank:
            return distance <= greatest + Self.weaponFaceDistance
        case .flankDistant:
            return distance <= greatest + Self.weaponFaceNearDistance
        case .searchPath, .goToAlly:
            return false
        default:
            return true
        }
    }
}
