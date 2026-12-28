// Melee magnetism: each term of the rule, what stops it, the tracker, and the actor
// the view ray picks (docs/skyrim/combat/assist.md#melee-magnetism).

import OpenSkyFormatsESM
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct MeleeMagnetismTests {
    private static let enemy = ReferenceKey.generated(7)

    /// A drawn weapon, an actor at the feet, a speed of 700, a frame of one second, and the
    /// program's own factors, which let every term work.
    private func frame(strafe: Float = 0, distance: Float = 0) -> MeleeMagnetism.Frame {
        var frame = MeleeMagnetism.Frame()
        frame.speed = 700
        frame.strafe = strafe
        frame.distance = distance
        frame.deltaTime = 1
        frame.weaponDrawn = true
        frame.targetIsActor = true
        frame.turnSpeed = .pi
        frame.changedFactors = .init(strafeHeading: 0.5, heading: 1, looking: 10)
        return frame
    }

    @Test func theStrafeTermIsSpeedTimesStrafeOver350() {
        #expect(MeleeMagnetism.strafeTerm(frame(strafe: 1)) == 2)
        #expect(MeleeMagnetism.strafeTerm(frame(strafe: -0.5)) == -1)
    }

    @Test func theTargetTermFoldsTheAngleIntoAQuarterTurn() {
        var moving = frame()
        #expect(MeleeMagnetism.targetTerm(moving) == 0, "a still target has no term")
        moving.targetVelocity = SIMD2(0, 350)
        #expect(abs(MeleeMagnetism.targetTerm(moving) + 1) < 0.0001)
        moving.targetVelocity = SIMD2(-350, 350)
        #expect(abs(MeleeMagnetism.targetTerm(moving) + 0.5 * Float(2).squareRoot()) < 0.0001)
        moving.targetVelocity = SIMD2(-350, 0.0001)
        #expect(abs(MeleeMagnetism.targetTerm(moving)) < 0.001)
        moving.targetIsActor = false
        moving.targetVelocity = SIMD2(0, 350)
        #expect(MeleeMagnetism.targetTerm(moving) == 0, "an object has no target term")
    }

    @Test func aStrafeAndAMovingTargetBothTurnTowardTheTarget() {
        #expect(MeleeMagnetism.change(frame(strafe: 1)).heading == 1, "right strafe, left turn")
        var moving = frame(strafe: 1)
        moving.targetVelocity = SIMD2(0, -700)
        #expect(abs(MeleeMagnetism.change(moving).heading) < 0.0001, "both move right: no turn")
        moving.strafe = 0
        moving.look = SIMD2(0.0001, 0)
        #expect(MeleeMagnetism.change(moving).heading < -0.99, "the target moves right")
    }

    @Test func theTurnFadesToNothingAt750Units() {
        #expect(MeleeMagnetism.fade(frame(distance: 375)) == 0.5)
        #expect(abs(MeleeMagnetism.change(frame(strafe: 1, distance: 375)).heading - 0.5) < 0.0001)
        #expect(MeleeMagnetism.change(frame(strafe: 1, distance: 750)) == .none)
        #expect(MeleeMagnetism.change(frame(strafe: 1, distance: 2000)) == .none)
    }

    @Test func withStockValuesOnlyTheLookTermWorks() {
        var still = frame(strafe: 1)
        still.changedFactors = nil
        still.targetVelocity = SIMD2(0, 700)
        #expect(MeleeMagnetism.change(still) == .none)
        still.targetIsActor = false
        #expect(MeleeMagnetism.change(still) == .none)
    }

    @Test(arguments: [1.0 / 30, 1.0 / 60, 1.0 / 120] as [Float])
    func theLookTermTakesAFixedShareOfTheTurnToTheSide(deltaTime: Float) {
        var looking = frame(distance: 700)
        looking.changedFactors = nil
        looking.look = SIMD2(0.05, 0.05)
        looking.deltaTime = deltaTime
        let actor = MeleeMagnetism.change(looking)
        #expect(abs(actor.heading + 0.05 * 0.3183) < 0.0001, "31.8% off, at any distance")
        #expect(actor.pitch == 0)
        looking.targetIsActor = false
        let object = MeleeMagnetism.change(looking)
        #expect(abs(object.heading + 0.05 * 0.1592) < 0.0001, "15.9% off")
        #expect(abs(object.pitch + 0.05 * 0.5 * deltaTime) < 0.00001)
        looking.turnSpeed = 2 * .pi
        #expect(abs(MeleeMagnetism.change(looking).heading + 0.05 * 0.3183) < 0.0001)
    }

    @Test func aTinyLookIsNotSlowed() {
        var looking = frame()
        looking.look = SIMD2(0.0001, 0.000005)
        #expect(MeleeMagnetism.change(looking) == .none)
    }

    @Test func theRuleStopsWithoutInputWhileRidingAndAtAnActorWithASheathedWeapon() {
        #expect(MeleeMagnetism.stops(frame()), "all inputs are zero")
        #expect(!MeleeMagnetism.stops(frame(strafe: 1)))
        var riding = frame(strafe: 1)
        riding.isRiding = true
        #expect(MeleeMagnetism.change(riding) == .none)
        var sheathed = frame(strafe: 1)
        sheathed.weaponDrawn = false
        #expect(MeleeMagnetism.change(sheathed) == .none)
        sheathed.targetIsActor = false
        sheathed.look = SIMD2(0.01, 0)
        #expect(MeleeMagnetism.change(sheathed) != .none, "an object needs no drawn weapon")
        var paused = frame(strafe: 1)
        paused.deltaTime = 0
        #expect(MeleeMagnetism.change(paused) == .none)
    }

    @Test func theTrackerReadsTheTargetsTravelAndKeepsTheLastTurn() {
        var tracker = MeleeMagnetismTracker()
        var held = frame()
        held.look = SIMD2(0.0001, 0)
        let first = MeleeMagnetism.Sighting(actor: Self.enemy, position: SIMD3(300, 0, 0))
        let still = tracker.step(held, sighting: first, feet: .zero)
        #expect(abs(still.heading) < 0.001, "no travel is known at the first sighting")
        let moved = MeleeMagnetism.Sighting(actor: Self.enemy, position: SIMD3(300, 350, 0))
        let turn = tracker.step(held, sighting: moved, feet: .zero)
        #expect(turn.heading > 0.1, "the target moved left, so the view turns left")
        #expect(tracker.isTurning && tracker.lastTarget == moved && tracker.lastChange == turn)
        let gone = tracker.step(held, sighting: nil, feet: .zero)
        #expect(gone == .none && !tracker.isTurning && tracker.lastChange == turn)
        tracker.isEnabled = false
        #expect(tracker.step(frame(strafe: 1), sighting: moved, feet: .zero) == .none)
    }

    @Test func theLastActorBeforeAWallIsPicked() throws {
        let ray = try #require(InteractionRay(
            origin: SIMD3(0, 0, 64), direction: SIMD3(1, 0, 0), maximumDistance: 750
        ))
        let near = MeleeTarget(key: .generated(1), feet: SIMD3(400, 5, 0))
        let far = MeleeTarget(key: .generated(2), feet: SIMD3(600, 0, 0))
        let aside = MeleeTarget(key: .generated(3), feet: SIMD3(200, 100, 0))
        let beyond = MeleeTarget(key: .generated(4), feet: SIMD3(900, 0, 0))
        let all = [far, aside, near, beyond]
        #expect(MeleeMagnetismPick.lastActor(along: ray, actors: all) == .generated(2))
        #expect(MeleeMagnetismPick.lastActor(along: ray, actors: all, wallDistance: 500)
            == .generated(1))
        #expect(MeleeMagnetismPick.lastActor(along: ray, actors: [aside, beyond]) == nil)
    }

    @Test func aNearMissOfUpToSixteenUnitsCounts() throws {
        let ray = try #require(InteractionRay(
            origin: SIMD3(0, 0, 64), direction: SIMD3(1, 0, 0), maximumDistance: 750
        ))
        let radius = MeleeTarget(key: .generated(1), feet: .zero).capsule.radius
        let grazed = MeleeTarget(key: .generated(1), feet: SIMD3(400, radius + 15, 0))
        let missed = MeleeTarget(key: .generated(1), feet: SIMD3(400, radius + 17, 0))
        #expect(MeleeMagnetismPick.lastActor(along: ray, actors: [grazed]) == .generated(1))
        #expect(MeleeMagnetismPick.lastActor(along: ray, actors: [missed]) == nil)
    }
}
