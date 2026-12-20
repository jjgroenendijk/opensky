// Who gets a mover when all slots are taken (docs/opensky/combat/loop.md#how-many-fight-at-once).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverCapTests {
    /// Eight sandboxing walkers fill the cap; a fighter's move still starts and parks one
    /// of them. A fighter never takes another fighter's slot.
    @Test
    func aFighterTakesTheSlotOfAWalkerThatIsNotFighting() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        func key(_ index: Int) -> ReferenceKey {
            .plugin(name: "movement.esm", objectID: UInt32(index))
        }
        var walkers = NPCMovementRuntime()
        for index in 1 ... NPCMovementRuntime.maximumSimultaneousMovers {
            let started = walkers.start(NPCMovementRuntimeTests.start(
                actor: key(index),
                path: path
            ))
            #expect(started)
        }
        var fighter = NPCMovementRuntimeTests.start(actor: key(99), path: path)
        fighter.isCombat = true
        let fighterStarted = walkers.start(fighter)
        #expect(fighterStarted)
        #expect(walkers.activeMoverCount == NPCMovementRuntime.maximumSimultaneousMovers)
        #expect(walkers.readouts().contains { $0.actor == key(99) && $0.state == .moving })

        var fighters = NPCMovementRuntime()
        for index in 1 ... NPCMovementRuntime.maximumSimultaneousMovers {
            var start = NPCMovementRuntimeTests.start(actor: key(index), path: path)
            start.isCombat = true
            let started = fighters.start(start)
            #expect(started)
        }
        let ninthStarted = fighters.start(fighter)
        #expect(!ninthStarted)
    }
}
