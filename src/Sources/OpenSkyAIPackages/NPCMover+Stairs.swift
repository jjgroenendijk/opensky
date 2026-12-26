// What a walker on stairs material does: its slow walk speeds up, and its stuck check rests.
// See docs/skyrim/ai/failed-paths.md#on-stairs-material.

import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface

/// The speeds on stairs, in units a second.
nonisolated enum NPCStairsWalk {
    /// A slower walk is not raised.
    static let leastWanted: Float = 5
    /// The lowest speed a walker wants on stairs.
    static let wanted: Float = 80

    static func raised(_ speed: Float) -> Float {
        speed >= leastWanted ? max(speed, wanted) : speed
    }
}

extension NPCMover {
    /// Reads what the walker touches after its step. The stuck window starts again when the
    /// walker comes onto stairs or leaves them.
    mutating func noteTouchedBodies(world: NPCMovementWorld) {
        let wasOnStairs = touched.isOnStairs
        controller.note(
            &touched, yaw: yaw, land: world.sampleGround,
            query: WalkStep.solidQuery(of: self, world: world)
        )
        if touched.isOnStairs != wasOnStairs {
            stuckCheck.clear()
        }
    }

    /// The speed the walker wants, raised on stairs up to its run speed.
    func stairsSpeed(_ speed: Float, atMost limit: Float) -> Float {
        guard touched.isOnStairs else { return speed }
        return max(speed, min(NPCStairsWalk.raised(speed), limit))
    }

    /// The speed the brake at the end of the path aims at.
    var brakeEndSpeed: Float {
        touched.isOnStairs && stuckCheck.isHeld && !followsStaticPath
            ? NPCStairsWalk.wanted : NPCPathEnd.endSpeed
    }
}
