// When the flight of a dragon reads its fight
// (docs/skyrim/combat/groups.md#ignore-combat).

import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct DragonFightGoalTests {
    private static let dragon = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    /// A tamed dragon keeps its target, and still follows the package that lands it.
    @Test(arguments: [false, true]) func anIgnoreCombatPackageKeepsTheFightOut(ignores: Bool) {
        let host = ActorHost()
        let machine = FakeCombatBehaviorMachinePort()
        machine.flightValue = CombatFlightCycle()
        machine.settingsValue = .standard
        let loop = FakeCombatLoopRuntimePort()
        loop.targets = [Self.dragon: Self.foe]
        loop.behaviors = [Self.dragon: machine]
        host.fakeCombat.loop = loop
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: SIMD3(100, 0, 0)
        )
        host.fakePackages.flightTargetResult = .ground
        host.fakePackages.ignoresCombatResult = ignores
        let candidate = DragonFlightWorldAdapter(game: host, stage: nil).candidates
            .candidate(CombatActorObservation(key: Self.dragon, feet: .zero))
        #expect((candidate.fight == nil) == ignores)
        #expect((candidate.target == nil) == ignores)
        #expect(candidate.packageFlight == .ground)
    }
}
