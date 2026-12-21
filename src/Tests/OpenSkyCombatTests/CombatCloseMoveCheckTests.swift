// What ends or cancels a close-range move while its actor still walks.
// Rules: docs/skyrim/formats/combat-style.md#close-range-movement.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyConditions
import simd
import Testing

@MainActor
struct CombatCloseMoveCheckTests {
    private typealias Fixture = CombatBehaviorFixture
    private typealias Loop = CombatCloseMoveLoop

    private static func rules(
        circle: Float = 0, fallback: Float = 0, backOff: Float = 0
    ) -> Loop.Rules {
        var settings = CombatCloseRangeSettings()
        settings.circleChance = circle
        settings.fallbackChance = fallback
        settings.backOffChance = backOff
        return Loop.Rules(settings: settings, backOffDistance: 100)
    }

    /// Starts the move `rules` make certain, then checks it once with `edit` applied to an
    /// actor of radius 20 that walks straight away. Returns the loop after the check.
    private static func checked(
        _ rules: Loop.Rules, distance: Float, edit: (inout CombatBehaviorInputs) -> Void
    ) -> Loop {
        var loop = Loop()
        var random = ConditionRandom(seed: 9)
        var inputs = Fixture.inputs(distance: distance)
        inputs.actorRadius = 20
        inputs.target.radius = 30
        _ = loop.advance(now: 0, inputs: inputs, rules: rules, random: &random)
        inputs.pathPoint = SIMD3(distance + 100, 0, 0)
        edit(&inputs)
        _ = loop.advance(now: 0.5, inputs: inputs, rules: rules, random: &random)
        return loop
    }

    @Test func aBackOffEndsWhenTheActorMovesInButNotWhenTheTargetDoes() {
        let rules = Self.rules(backOff: 1)
        let inward = Self.checked(rules, distance: 50) { $0.actorVelocity = SIMD3(-50, 0, 0) }
        #expect(inward.startedCount == 1)
        #expect(inward.move == nil)
        let followed = Self.checked(rules, distance: 50) { $0.targetVelocity = SIMD3(50, 0, 0) }
        #expect(followed.move?.kind == .backOff)
    }

    /// The circle's limits: 1024 units plus both radii half a second ahead, and a path point
    /// within half the reach of the target.
    @Test func aCircleEndsFarFromTheTargetOrWithItsPathPointNearIt() {
        let rules = Self.rules(circle: 1)
        #expect(Self.checked(rules, distance: 200) { _ in }.move?.kind == .circle)
        let inside = Self.checked(rules, distance: 200) { $0.targetVelocity.x = -2 * 870 }
        #expect(inside.move?.kind == .circle)
        let outside = Self.checked(rules, distance: 200) { $0.targetVelocity.x = -2 * 880 }
        #expect(outside.move == nil)
        let near = Self.checked(rules, distance: 200) {
            $0.pathPoint = SIMD3(0, Fixture.reach * 0.5 - 1, 0)
        }
        #expect(near.move == nil)
    }

    @Test func aFallbackIsCancelledFarOffOrMovingInAndWaitsThreeQuarters() {
        let rules = Self.rules(fallback: 1)
        #expect(Self.checked(rules, distance: 150) { _ in }.move?.kind == .fallBack)
        let far = Self.checked(rules, distance: 150) { $0.targetVelocity.x = -2 * 157 }
        #expect(far.move == nil)
        #expect(far.nextPass == 0.5 + 0.75)
        let kept = Self.checked(rules, distance: 150) { $0.targetVelocity.x = -2 * 155 }
        #expect(kept.move?.kind == .fallBack)
        let inward = Self.checked(rules, distance: 150) { $0.actorVelocity.x = -50 }
        #expect(inward.move == nil)
        let atItsPoint = Self.checked(rules, distance: 150) {
            $0.actorVelocity.x = -50
            $0.pathPoint = $0.actorPosition + SIMD3(29, 0, 0)
        }
        #expect(atItsPoint.move?.kind == .fallBack, "within 1.5 radii nothing cancels it")
    }

    /// The angle is between the path point and the target, seen from the actor.
    @Test(arguments: [
        (Float(10), true), (45, false), (95, true), (155, true), (165, false), (180, false)
    ])
    func aFallbackIsCancelledByTheAngleOfItsPathPoint(degrees: Float, cancels: Bool) {
        let loop = Self.checked(Self.rules(fallback: 1), distance: 150) {
            let turn = degrees * .pi / 180
            $0.pathPoint = $0.actorPosition + SIMD3(-cos(turn), sin(turn), 0) * 100
        }
        #expect((loop.move == nil) == cancels)
    }
}
