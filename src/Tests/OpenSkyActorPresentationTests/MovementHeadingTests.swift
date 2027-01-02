// The turn, direction, and blend hold rules of a moving actor.

import OpenSkyWorldInterface
import simd
import Testing

struct MovementHeadingTests {
    @Test
    func aTurnStartsAndStopsAtOneDegreePerSecond() {
        let still = MovementHeading(turnDelta: 0.5, direction: 0)
        let left = MovementHeading(turnDelta: 1, direction: 0)
        let right = MovementHeading(turnDelta: -30, direction: 0)
        #expect(still.actions(after: MovementHeading()).isEmpty)
        #expect(left.actions(after: still) == [.turnLeft])
        #expect(right.actions(after: left) == [.turnRight])
        #expect(still.actions(after: right) == [.turnStop])
    }

    @Test
    func theDirectionNamesAHalfAndASide() {
        let ahead = MovementHeading(turnDelta: 0, direction: 0)
        let back = MovementHeading(turnDelta: 0, direction: 0.5)
        let left = MovementHeading(turnDelta: 0, direction: 0.75)
        #expect(back.actions(after: ahead) == [.moveBackward, .moveRight])
        #expect(left.actions(after: back) == [.moveForward, .moveLeft])
        #expect(ahead.actions(after: left).isEmpty)
    }

    /// The hold lasts while the actor brakes, and ends when it moves the wished way.
    @Test
    func aTurnBackHoldsTheBlendUntilTheActorMovesTheWishedWay() {
        var hold = MovementBlendHold()
        let ahead = SIMD2<Float>(0, 300)
        let start = hold.event(from: .zero, wished: ahead, to: ahead)
        let turn = hold.event(from: ahead, wished: -ahead, to: ahead / 2)
        let braking = hold.event(from: ahead / 2, wished: -ahead, to: .zero)
        let back = hold.event(from: .zero, wished: -ahead, to: -ahead)
        let stop = hold.event(from: -ahead, wished: .zero, to: .zero)
        #expect([start, turn, braking] == ["CyclicCrossBlend", "CyclicFreeze", nil])
        #expect([back, stop] == ["CyclicCrossBlend", "CyclicFreeze"])
        #expect(!hold.isHeld)
    }

    @Test
    func anEndOfTheWishEndsTheHoldAtAStandstill() {
        var hold = MovementBlendHold()
        let ahead = SIMD2<Float>(0, 300)
        _ = hold.event(from: ahead, wished: -ahead, to: ahead / 2)
        #expect(hold.isHeld)
        let end = hold.event(from: ahead / 2, wished: .zero, to: .zero)
        #expect(end == "CyclicCrossBlend")
        #expect(!hold.isHeld)
    }
}
