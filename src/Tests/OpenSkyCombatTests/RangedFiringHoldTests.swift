@testable import OpenSkyCombat
import OpenSkyCombatInterface
import simd
import Testing

struct RangedFiringHoldTests {
    private let step: Float = 1.0 / 60

    @Test func firesAtOnceWhenTheTargetIsAhead() {
        var hold = RangedFiringHold()
        #expect(hold.step(
            facing: CombatShotFacing(yaw: 0, toTarget: 0.2),
            deltaTime: step,
            test: { _ in
                .clear(aim: nil)
            }
        ) == .fire)
    }

    @Test func holdsOutsideTheArcAndChecksAgainAfterAQuarterSecond() {
        var hold = RangedFiringHold()
        #expect(hold.step(
            facing: CombatShotFacing(yaw: 0, toTarget: 1),
            deltaTime: step,
            test: { _ in .clear(aim: nil) }
        )
            == .hold)
        // The actor has turned, but the next check is 0.25 s after the first.
        for _ in 0 ..< 13 {
            #expect(hold.step(
                facing: CombatShotFacing(yaw: 0.9, toTarget: 1),
                deltaTime: step,
                test: { _ in .clear(aim: nil) }
            )
                == .hold)
        }
        var fired = false
        for _ in 0 ..< 3 where !fired {
            fired = hold.step(
                facing: CombatShotFacing(yaw: 0.9, toTarget: 1),
                deltaTime: step,
                test: { _ in .clear(aim: nil) }
            )
                == .fire
        }
        #expect(fired)
    }

    /// The hold is picked once, at the first step, and the checks start after it.
    @Test func theFirstCheckWaitsForTheHoldTime() {
        var hold = RangedFiringHold()
        hold.pickHold { 0.5 }
        hold.pickHold { 9 }
        #expect(hold.holdSeconds == 0.5)
        var asked = 0
        var seconds: Float = 0
        while seconds < 2 {
            seconds += step
            let decision = hold.step(
                facing: CombatShotFacing(yaw: 0, toTarget: 0),
                deltaTime: step
            ) { _ in
                asked += 1
                return .clear(aim: nil)
            }
            if decision == .fire {
                break
            }
        }
        #expect(abs(seconds - 0.5) < 0.05)
        #expect(asked == 1)
    }

    @Test func givesUpAfterTenSeconds() {
        var hold = RangedFiringHold()
        var last = RangedFiringHold.Decision.hold
        for _ in 0 ..< 601 {
            last = hold.step(
                facing: CombatShotFacing(yaw: 0, toTarget: .pi),
                deltaTime: step,
                test: { _ in .clear(aim: nil) }
            )
        }
        #expect(last == .giveUp)
    }

    @Test func theArcWrapsAroundThePole() {
        #expect(CombatShotFacing(yaw: 3.1, toTarget: -3.1).isWithin(RangedFiringHold.halfArc))
        // 30 degrees is the whole arc, so 15 lie to each side.
        #expect(CombatShotFacing(yaw: 0, toTarget: 14 * .pi / 180)
            .isWithin(RangedFiringHold.halfArc))
        #expect(!CombatShotFacing(yaw: 0, toTarget: 16 * .pi / 180)
            .isWithin(RangedFiringHold.halfArc))
    }

    /// A target out of range or lost holds the shot, but the line is not blocked by it.
    @Test func onlyABlockedLineMovesTheAimPoint() {
        var hold = RangedFiringHold()
        let ahead = CombatShotFacing(yaw: 0, toTarget: 0)
        for refusal in [CombatShotTest.outOfRange, .lost] {
            for _ in 0 ..< 8 {
                #expect(hold.step(facing: ahead, deltaTime: 0.25) { _ in refusal } == .hold)
            }
        }
        #expect(!hold.aimsNormally)
        let aim = SIMD3<Float>(1, 2, 3)
        #expect(hold.step(facing: ahead, deltaTime: 0.25) { _ in .clear(aim: aim) } == .fire)
        #expect(hold.aim == aim)
    }

    /// The line is asked about only when the aim fits. After more than 1.5 s without a clear
    /// answer the shot aims at the normal point, until the first clear one.
    @Test func aBlockedLineChangesTheAimPointAfterOneAndAHalfSeconds() {
        var hold = RangedFiringHold()
        var asked: [Bool] = []
        _ = hold.step(facing: CombatShotFacing(yaw: 0, toTarget: .pi), deltaTime: 0.25) {
            asked.append($0)
            return .clear(aim: nil)
        }
        #expect(asked.isEmpty)
        for _ in 0 ..< 8 {
            #expect(hold.step(facing: CombatShotFacing(yaw: 0, toTarget: 0), deltaTime: 0.25) {
                asked.append($0)
                return .blocked
            } == .hold)
        }
        #expect(asked == [false, false, false, false, false, false, false, true])
        #expect(hold.step(facing: CombatShotFacing(yaw: 0, toTarget: 0), deltaTime: 0.25) { _ in
            .clear(aim: nil)
        } == .fire)
        #expect(hold.aimsNormally)
        #expect(hold.step(facing: CombatShotFacing(yaw: 0, toTarget: 0), deltaTime: 0.25) { _ in
            .clear(aim: nil)
        } == .fire)
        #expect(!hold.aimsNormally)
    }
}
