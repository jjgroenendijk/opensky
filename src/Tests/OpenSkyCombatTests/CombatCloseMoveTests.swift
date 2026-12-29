// The circle, fall back, and back off of a fighter in range, and what ends them.
// Rules: docs/skyrim/formats/combat-style.md#close-range-movement.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import simd
import Testing

@MainActor
struct CombatCloseMoveTests {
    private typealias Fixture = CombatMoveLoopFixture

    private static func circling(distance: Float = 150) -> Fixture {
        Fixture(distance: distance) { $0.closeRange.circleChance = 1 }
    }

    private static func fallingBack(distance: Float = 150) -> Fixture {
        Fixture(distance: distance) { $0.closeRange.fallbackChance = 1 }
    }

    private static func backingOff() -> Fixture {
        Fixture(distance: 60) { $0.closeRange.backOffChance = 1 }
    }

    @Test func theStyleValuesLerpBetweenTheGameSettings() {
        let settings = CombatCloseRangeRanges().settings(circle: 0.2, fallback: 0.2)
        #expect(abs(settings.circleChance - 0.15) < 0.0001)
        #expect(abs(settings.fallbackChance - 0.1) < 0.0001)
        #expect(abs(settings.fallbackDistance - 128) < 0.0001)
        #expect(abs(settings.fallbackWaitSeconds - 0.9) < 0.0001)
        #expect(abs(settings.circleAngleMax - 42) < 0.0001)
        #expect(CombatSettingRange(0, 1).lerp(.nan) == 0)
        #expect(CombatBehaviorSettings.standard.tuned(by: .neutral).closeRange == settings)
    }

    @Test func aBackOffWalksOutToTheReachAndEndsWhenTheActorMovesIn() {
        var fight = Self.backingOff()
        let order = fight.walk()
        #expect(order?.way == .straight([SIMD3(133.75, 0, 0)], leastLength: 64))
        #expect(order?.pace == .fastWalk)
        fight.inputs.targetVelocity = SIMD3(50, 0, 0)
        _ = fight.step(0.2)
        #expect(fight.loop.move?.kind == .backOff)
        fight.inputs.actorVelocity = SIMD3(-50, 0, 0)
        #expect(fight.step(0.2).stops)
        #expect(fight.loop.move == nil)
    }

    @Test func noMoveStartsWhileTheTargetLeavesOrTheActorLooksAway() {
        var fight = Self.backingOff()
        fight.inputs.targetVelocity = SIMD3(-10, 0, 0)
        #expect(fight.walk(limit: 1) == nil)
        fight = Self.backingOff()
        fight.inputs.facingError = 31 * .pi / 180
        #expect(fight.walk(limit: 1) == nil)
        fight.inputs.facingError = 0
        fight.inputs.actorPosition.x = 101
        #expect(fight.walk(limit: 1) == nil, "past 0.75 of the reach it stands")
    }

    @Test func aCircleTurnsAboutTheTargetToAFreePlace() {
        var fight = Self.circling()
        let order = fight.walk()
        #expect(order?.kind == .circle)
        #expect(order?.needsSight == true && order?.booksGoal == true)
        let points = order?.points ?? []
        #expect(points.count == 2)
        for point in points {
            let angle = abs(atan2f(point.y, point.x)) * 180 / .pi
            #expect(abs(simd_length(point) - 150) < 0.01)
            #expect((29.9 ... 42.1).contains(angle))
        }
    }

    @Test func aCircleAgainstThePlayerTurnsLessAndKeepsBeforeItsFace() {
        var fight = Self.circling()
        fight.inputs.targetIsPlayer = true
        let points = fight.walk()?.points ?? []
        #expect(!points.isEmpty)
        #expect(points.allSatisfy { abs(atan2f($0.y, $0.x)) * 180 / .pi <= 42 * 0.75 + 0.1 })
        fight = Self.circling()
        fight.inputs.targetYaw = .pi
        #expect(fight.walk(limit: 1) == nil)
        fight = Self.circling()
        fight.inputs.actorRadius = 200
        #expect(fight.walk(limit: 1) == nil, "the least angle is over the cap")
    }

    @Test func aCircleEndsFarFromTheTargetOrWithItsPathPointNearIt() {
        var fight = Self.circling()
        _ = fight.walk()
        fight.inputs.targetVelocity.x = -2 * 1040
        _ = fight.step(0.2)
        #expect(fight.loop.move?.kind == .circle)
        fight.inputs.targetVelocity.x = -2 * 1050
        _ = fight.step(0.2)
        #expect(fight.loop.move == nil)
        fight = Self.circling()
        _ = fight.walk()
        fight.inputs.pathPoint = SIMD3(0, 66, 0)
        _ = fight.step(0.2)
        #expect(fight.loop.move == nil)
    }

    @Test func aFallBackGoesOutWhileTheTargetFacesTheActorThenWaits() {
        var fight = Self.fallingBack()
        let order = fight.walk()
        #expect(order?.points == [SIMD3(133.75 + 128, 0, 0)])
        fight.inputs.pathPoint = nil
        _ = fight.step(0.1)
        #expect(fight.loop.move == nil)
        #expect(abs(fight.loop.nextPass - fight.loop.clock - 0.9) < 0.001)
        fight = Self.fallingBack()
        fight.inputs.targetYaw = .pi / 2
        #expect(fight.walk(limit: 1) == nil)
    }

    @Test func aFallBackIsCancelledFarOffOrMovingIn() {
        func after(_ edit: (inout CombatBehaviorInputs) -> Void) -> CombatMoveLoop {
            var fight = Self.fallingBack()
            _ = fight.walk()
            edit(&fight.inputs)
            _ = fight.step(0.6)
            return fight.loop
        }
        #expect(after { _ in }.move?.kind == .fallBack)
        let far = after { $0.targetVelocity.x = -2 * 276 }
        #expect(far.move == nil)
        #expect(abs(far.nextPass - far.clock - 0.75) < 0.001)
        #expect(after { $0.targetVelocity.x = -2 * 274 }.move != nil)
        #expect(after { $0.actorVelocity.x = -50 }.move == nil)
        let near = after {
            $0.actorVelocity.x = -50
            $0.pathPoint = $0.actorPosition + SIMD3(20, 0, 0)
        }
        #expect(near.move != nil, "within 1.5 radii nothing cancels it")
    }

    /// The 20 degree rule: the angle between the path point and the target, at the actor.
    @Test(arguments: [
        (Float(10), false), (45, true), (95, false), (155, false), (165, true), (180, true)
    ])
    func aRetreatGoesOnByTheAngleOfItsPathPoint(degrees: Float, goesOn: Bool) {
        var fight = Self.fallingBack()
        _ = fight.walk()
        let turn = degrees * .pi / 180
        fight.inputs.pathPoint = fight.inputs.actorPosition
            + SIMD3(-cosf(turn), sinf(turn), 0) * 100
        _ = fight.step(0.6)
        #expect((fight.loop.move != nil) == goesOn)
    }

    @Test func aClipThatDrivesTheBodyStartsNoMove() {
        for var fight in [Self.circling(), Self.fallingBack(), Self.backingOff()] {
            fight.inputs.moves.clipDrives = true
            #expect(fight.walk(limit: 1) == nil)
        }
    }
}
