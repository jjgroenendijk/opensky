@testable import OpenSkyCombat
import Testing

struct RangedFiringHoldTests {
    private let step: Float = 1.0 / 60

    @Test func firesAtOnceWhenTheTargetIsAhead() {
        var hold = RangedFiringHold()
        #expect(hold.step(yaw: 0, directionToTarget: 0.2, deltaTime: step, isClear: { _ in
            true
        }) == .fire)
    }

    @Test func holdsOutsideTheArcAndChecksAgainAfterAQuarterSecond() {
        var hold = RangedFiringHold()
        #expect(hold.step(yaw: 0, directionToTarget: 1, deltaTime: step, isClear: { _ in true })
            == .hold)
        // The actor has turned, but the next check is 0.25 s after the first.
        for _ in 0 ..< 13 {
            #expect(hold.step(
                yaw: 0.9,
                directionToTarget: 1,
                deltaTime: step,
                isClear: { _ in true }
            )
                == .hold)
        }
        var fired = false
        for _ in 0 ..< 3 where !fired {
            fired = hold.step(
                yaw: 0.9,
                directionToTarget: 1,
                deltaTime: step,
                isClear: { _ in true }
            )
                == .fire
        }
        #expect(fired)
    }

    @Test func givesUpAfterTenSeconds() {
        var hold = RangedFiringHold()
        var last = RangedFiringHold.Decision.hold
        for _ in 0 ..< 601 {
            last = hold.step(
                yaw: 0,
                directionToTarget: .pi,
                deltaTime: step,
                isClear: { _ in true }
            )
        }
        #expect(last == .giveUp)
    }

    @Test func theArcWrapsAroundThePole() {
        #expect(RangedFiringHold.isInArc(yaw: 3.1, directionToTarget: -3.1))
        // 30 degrees is the whole arc, so 15 lie to each side.
        #expect(RangedFiringHold.isInArc(yaw: 0, directionToTarget: 14 * .pi / 180))
        #expect(!RangedFiringHold.isInArc(yaw: 0, directionToTarget: 16 * .pi / 180))
    }

    /// The line is asked about only when the aim fits. After more than 1.5 s without a clear
    /// answer the shot aims at the normal point, until the first clear one.
    @Test func aBlockedLineChangesTheAimPointAfterOneAndAHalfSeconds() {
        var hold = RangedFiringHold()
        var asked: [Bool] = []
        _ = hold.step(yaw: 0, directionToTarget: .pi, deltaTime: 0.25) {
            asked.append($0)
            return true
        }
        #expect(asked.isEmpty)
        for _ in 0 ..< 8 {
            #expect(hold.step(yaw: 0, directionToTarget: 0, deltaTime: 0.25) {
                asked.append($0)
                return false
            } == .hold)
        }
        #expect(asked == [false, false, false, false, false, false, false, true])
        #expect(hold.step(yaw: 0, directionToTarget: 0, deltaTime: 0.25) { _ in true } == .fire)
        #expect(hold.aimsNormally)
        #expect(hold.step(yaw: 0, directionToTarget: 0, deltaTime: 0.25) { _ in true } == .fire)
        #expect(!hold.aimsNormally)
    }
}
