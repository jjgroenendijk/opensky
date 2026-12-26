// What a walker on stairs material does: its stuck check rests.
// See docs/skyrim/ai/failed-paths.md#on-stairs-material.

import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface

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
}
