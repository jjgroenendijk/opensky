// Corpses settle behind a loading screen, as loose bodies do.
// See docs/skyrim/physics/rest.md#settling-behind-a-loading-screen.

public import OpenSkyFormatsESM

nonisolated extension RagdollWorld {
    /// Runs the ragdolls for four seconds and puts them all to rest. One that `skips` names
    /// rests in the pose it has.
    public mutating func settle(
        in world: DynamicStepWorld, skips: (ReferenceKey) -> Bool = { _ in false }
    ) {
        let moving = ragdolls.indices.filter { !skips(ragdolls[$0].key) }
        for index in moving {
            ragdolls[index].instance.wake()
            wasSettled.remove(ragdolls[index].key)
        }
        for _ in 0 ..< (moving.isEmpty ? 0 : BodySettling.stepCount) {
            beginPinFrame(PhysicsStep.fixedTimeStep)
            for index in moving {
                ragdolls[index].instance.stepAwake(world: world, dt: PhysicsStep.fixedTimeStep)
            }
            solveLinks(dt: PhysicsStep.fixedTimeStep, timeLeft: 0)
        }
        for index in ragdolls.indices {
            ragdolls[index].instance.putToRest()
        }
        recordSettled()
    }
}
