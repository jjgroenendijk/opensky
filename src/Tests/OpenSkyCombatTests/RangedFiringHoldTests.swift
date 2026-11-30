import OpenSkyCombat
import Testing

struct RangedFiringHoldTests {
    private let step: Float = 1.0 / 60

    @Test func firesAtOnceWhenTheTargetIsAhead() {
        var hold = RangedFiringHold()
        #expect(hold.step(yaw: 0, directionToTarget: 0.4, deltaTime: step) == .fire)
    }

    @Test func holdsOutsideTheArcAndChecksAgainAfterAQuarterSecond() {
        var hold = RangedFiringHold()
        #expect(hold.step(yaw: 0, directionToTarget: 1, deltaTime: step) == .hold)
        // The actor has turned, but the next check is 0.25 s after the first.
        for _ in 0 ..< 13 {
            #expect(hold.step(yaw: 0.9, directionToTarget: 1, deltaTime: step) == .hold)
        }
        var fired = false
        for _ in 0 ..< 3 where !fired {
            fired = hold.step(yaw: 0.9, directionToTarget: 1, deltaTime: step) == .fire
        }
        #expect(fired)
    }

    @Test func givesUpAfterTenSeconds() {
        var hold = RangedFiringHold()
        var last = RangedFiringHold.Decision.hold
        for _ in 0 ..< 601 {
            last = hold.step(yaw: 0, directionToTarget: .pi, deltaTime: step)
        }
        #expect(last == .giveUp)
    }

    @Test func theArcWrapsAroundThePole() {
        #expect(RangedFiringHold.isInArc(yaw: 3.1, directionToTarget: -3.1))
        #expect(!RangedFiringHold.isInArc(yaw: 0, directionToTarget: 0.6))
    }
}
