// Which body of a contact wakes the other. See docs/opensky/physics/dynamic-bodies.md.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct DynamicBodyWakeTests {
    /// The solver lists the two bodies of a contact by index, and either can be the mover.
    @Test(arguments: [0, 1])
    func aMovingBodyWakesTheSleeperItMeets(mover: Int) {
        let world = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()])
        )
        let sleeper = 1 - mover
        var bodies = [Float(-1), 1].map { side in
            DynamicBodyScene.cube(
                key: .generated(side < 0 ? 1 : 2), center: SIMD3(side * 15, 0, 10)
            )
        }
        bodies[sleeper].isSleeping = true
        let start = bodies[sleeper].position.x
        let direction: Float = mover == 0 ? 1 : -1
        bodies[mover].linearVelocity.x = direction * 300

        DynamicBodyScene.run(bodies: &bodies, world: world, steps: 60)

        #expect((bodies[sleeper].position.x - start) * direction > 5)
    }

    /// One cube lies on another. The awake one is at rest, so it leaves its neighbour asleep.
    @Test(arguments: [0, 1])
    func aBodyAtRestLeavesItsNeighbourAsleep(resting: Int) {
        let world = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()])
        )
        var bodies = [Float(10), 30].enumerated().map { index, height in
            DynamicBodyScene.cube(
                key: .generated(UInt64(index + 1)), center: SIMD3(0, 0, height)
            )
        }
        let sleeper = 1 - resting
        bodies[sleeper].isSleeping = true
        bodies[resting].restingSteps = 1
        var wakes = 0
        for _ in 0 ..< 120 {
            DynamicBodyScene.run(bodies: &bodies, world: world, steps: 1)
            wakes += bodies[sleeper].isSleeping ? 0 : 1
        }
        #expect(wakes == 0)
        #expect(bodies[resting].isSleeping)
    }
}
