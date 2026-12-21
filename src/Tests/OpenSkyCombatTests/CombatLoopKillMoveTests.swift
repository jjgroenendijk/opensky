// An NPC asks for a kill move once, at the start of the attack it picked; a swing that
// starts out of reach plays as a normal swing.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatLoopKillMoveTests {
    private typealias Fixture = CombatLoopFixture

    /// Out of reach, but inside the distance a swing may start from with a hold of 3.
    private static let holdFeet = SIMD3<Float>(250, 0, 0)

    private static func spacedSession() -> (CombatLoopRuntime, FakeCombatWorld) {
        let (runtime, world) = Fixture.session()
        var settings = runtime.behaviorSettings
        settings.weaponRangeHoldMult = 3
        runtime.behaviorSettings = settings
        Fixture.engage(runtime, world)
        step(runtime, until: .spacing)
        world.place(Fixture.opponent, at: holdFeet)
        step(runtime, until: .windup)
        return (runtime, world)
    }

    @Test func aSwingThatStartsOutOfReachIsNotAKillMove() {
        let (runtime, world) = Self.spacedSession()
        #expect(runtime.phase(of: Fixture.opponent) == .windup)
        world.playsKillMoves = true
        world.place(Fixture.opponent, at: Fixture.closeFeet)
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 3)
        #expect(world.killMoveAttempts.isEmpty)
    }

    /// A normal right-hand swing tests the normal attack's tree, not the power attack's.
    @Test func aSwingTestsTheTreeOfItsOwnHandAndKind() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        world.place(Fixture.opponent, at: Fixture.closeFeet)
        for _ in 0 ..< 600 where world.killMoveActions.isEmpty {
            Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        }
        #expect(world.killMoveActions.first == KillMoveAttempt.attackAction)
    }

    /// Steps for at most five seconds until the opponent is in `phase`.
    private static func step(_ runtime: CombatLoopRuntime, until phase: CombatBehaviorPhase) {
        for _ in 0 ..< 300 where runtime.phase(of: Fixture.opponent) != phase {
            Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        }
    }
}
