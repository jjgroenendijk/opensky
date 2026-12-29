// How the runtime carries out a flank, a step aside for a clear shot, and the run to an ally.
// See docs/skyrim/combat/movement.md#flanking and docs/skyrim/combat/ranged-movement.md.

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct CombatFighterMovesTests {
    private typealias Fixture = CombatLoopFixture

    private static let bow = MeleeWeaponProfile(damage: 6, reach: 1, handType: .bow)

    /// Carries out one order of a fighter 600 units from the player.
    private static func carryOut(
        _ order: CombatMoveOrder, _ runtime: CombatLoopRuntime, _ world: FakeCombatWorld
    ) throws {
        let actor = try #require(world.actors.first)
        var step = CombatMoveStep()
        step.order = order
        CombatLoopRuntime.FighterMoves(
            owner: runtime, world: world, actor: actor,
            target: MeleeTarget(key: .player, feet: .zero),
            inputs: CombatBehaviorFixture.inputs(distance: 600)
        ).carryOut(step)
    }

    @Test func aFlankKeepsItsPointsAndBooksItsPlace() throws {
        let (runtime, world) = Fixture.session(feet: SIMD3(600, 0, 0))
        let arc = CombatPlaceBook.Arc(centre: .pi / 2, halfWidth: 0.2)
        let way = CombatFlankPath(
            via: [SIMD3(424, 424, 0), SIMD3(0, 600, 0)], goal: SIMD3(0, 141, 0), arc: arc
        )
        try Self.carryOut(CombatMoveOrder(.flank, .round([way]), pace: .run), runtime, world)
        let walk = try #require(world.walks.first?.walk)
        #expect(walk.via == way.via)
        #expect(walk.goal == way.goal)
        #expect(walk.keepsPathPoints)
        #expect(walk.skipsStraightLine)
        #expect(walk.avoids.last?.isHard == true)
        #expect(runtime.places[.player]?.arcs[Fixture.opponent] == arc)
    }

    @Test func aFlankWithoutAPathBooksNothing() throws {
        let (runtime, world) = Fixture.session(feet: SIMD3(600, 0, 0))
        world.movementSucceeds = false
        let way = CombatFlankPath(
            via: [], goal: SIMD3(0, 141, 0),
            arc: CombatPlaceBook.Arc(centre: .pi / 2, halfWidth: 0.2)
        )
        try Self.carryOut(CombatMoveOrder(.flank, .round([way])), runtime, world)
        #expect(runtime.places[.player]?.arcs[Fixture.opponent] == nil)
    }

    /// An archer tests its line of fire from the point it would step to.
    @Test func anArcherStepsAsideOnlyToAClearShot() throws {
        let (runtime, world) = Fixture.session(feet: SIMD3(600, 0, 0))
        world.weapons[Fixture.opponent] = Self.bow
        let order = CombatMoveOrder(
            .stepAside, .straight([SIMD3(600, 128, 0)], leastLength: nil), pace: .fastWalk
        )
        world.linesAreBlocked = true
        try Self.carryOut(order, runtime, world)
        #expect(world.walks.isEmpty)
        #expect(world.fireLines.last?.shift == SIMD3(0, 128, 0))
        world.linesAreBlocked = false
        try Self.carryOut(order, runtime, world)
        #expect(world.walks.map(\.walk.goal) == [SIMD3(600, 128, 0)])
    }

    /// An archer that lost sight of its target knows the nearest ally that fights it.
    @Test func anArcherWithoutSightKnowsItsNearestAlly() throws {
        let (runtime, world) = Fixture.session(feet: SIMD3(1500, 0, 0))
        let allyFeet = SIMD3<Float>(1000, 400, 0)
        world.actors.append(.init(key: Fixture.second, feet: allyFeet, name: "Second"))
        world.weapons[Fixture.second] = Self.bow
        world.styles[Fixture.opponent] = .neutral
        Fixture.engage(runtime, world, Fixture.second)
        Fixture.run(runtime, seconds: 0.2)
        let archer = try #require(world.actors.first { $0.key == Fixture.opponent })
        let ally = try #require(world.actors.first { $0.key == Fixture.second })
        var inputs = CombatBehaviorFixture.inputs(distance: 1500, state: .unaware)
        inputs.archery = NPCArcheryRange(style: .neutral, radius: 10)
        let reads = CombatLoopRuntime.BehaviorInputReads(owner: runtime)
        let target = MeleeTarget(key: .player, feet: .zero)
        reads.fillMoveInputs(&inputs, of: (archer, target), world: world)
        #expect(inputs.moves.unseenSeconds > 0)
        #expect(inputs.moves.ally == ally.feet)
        runtime.parkBehavior(of: Fixture.second)
        reads.fillMoveInputs(&inputs, of: (archer, target), world: world)
        #expect(inputs.moves.ally == nil)
    }
}
