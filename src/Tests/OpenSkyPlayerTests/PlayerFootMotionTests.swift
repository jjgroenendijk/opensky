@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

/// docs/skyrim/animation/locomotion-graph.md#fast-changes-in-third-person: 370 units per second
/// at 60 frames per second.
struct PlayerFootMotionTests {
    private static let frame: Float = 1 / 60
    private static let forward = SIMD2<Float>(0, 370)
    private static let right = SIMD2<Float>(370, 0)

    /// Steps `count` frames and returns the events by frame.
    private static func run(
        _ motion: inout PlayerFootMotion, _ wish: SIMD2<Float>, frames count: Int,
        isThirdPerson: Bool = true
    ) -> [Int: [String]] {
        var events: [Int: [String]] = [:]
        for index in 0 ..< count {
            let sent = motion.step(
                wish: wish, topSpeed: 370, isThirdPerson: isThirdPerson, dt: frame
            )
            if !sent.isEmpty {
                events[index] = sent
            }
        }
        return events
    }

    @Test func firstPersonFollowsTheWishAtOnce() {
        var motion = PlayerFootMotion()
        let events = Self.run(&motion, Self.right, frames: 1, isThirdPerson: false)
        #expect(events.isEmpty)
        #expect(motion.velocity == Self.right)
    }

    @Test func aStartIsLateAndThenTakesAQuarterSecond() {
        var motion = PlayerFootMotion()
        #expect(Self.run(&motion, Self.forward, frames: 8).isEmpty)
        #expect(motion.velocity == .zero)
        #expect(Self.run(&motion, Self.forward, frames: 14).isEmpty)
        #expect(motion.velocity.y < 370)
        #expect(Self.run(&motion, Self.forward, frames: 2).isEmpty)
        #expect(motion.velocity == Self.forward)
    }

    @Test func aFastTurnHoldsTheBlendAndThenFlipsTheDirection() {
        var motion = PlayerFootMotion()
        _ = Self.run(&motion, Self.forward, frames: 60)
        let before = Self.run(&motion, Self.right, frames: 9)
        #expect(before == [8: [ActorGraphNames.cyclicFreeze]])
        #expect(simd_distance(motion.velocity, SIMD2(17.4, 352.6)) < 0.2)
        let flip = Self.run(&motion, Self.right, frames: 1)
        #expect(flip == [0: [ActorGraphNames.cyclicCrossBlend]])
        #expect(simd_distance(motion.velocity, SIMD2(353, 0)) < 0.2)
        #expect(Self.run(&motion, Self.right, frames: 2).isEmpty)
        #expect(motion.velocity == Self.right)
    }

    @Test func aStopAndASmallTurnSendNothing() {
        var motion = PlayerFootMotion()
        _ = Self.run(&motion, Self.forward, frames: 60)
        let half = simd_normalize(SIMD2<Float>(1, 1)) * 370
        #expect(Self.run(&motion, half, frames: 30).isEmpty)
        #expect(Self.run(&motion, .zero, frames: 30).isEmpty)
        #expect(motion.velocity == .zero)
    }

    /// A player who stands keeps the last wished direction, and forward is the first one.
    @Test func aStartInANewDirectionSendsBothEvents() {
        var motion = PlayerFootMotion()
        let events = Self.run(&motion, -Self.forward, frames: 10)
        #expect(events == [
            8: [ActorGraphNames.cyclicFreeze], 9: [ActorGraphNames.cyclicCrossBlend]
        ])
        #expect(abs(motion.velocity.y + 370 * 4 / 60) < 0.1)
        #expect(Self.run(&motion, .zero, frames: 60).isEmpty)
        #expect(Self.run(&motion, -Self.forward, frames: 30).isEmpty)
        _ = Self.run(&motion, .zero, frames: 60)
        #expect(Self.run(&motion, Self.forward, frames: 30).count == 2)
    }

    @Test func lettingGoForOneFrameIsOneChange() {
        var motion = PlayerFootMotion()
        _ = Self.run(&motion, Self.forward, frames: 60)
        _ = Self.run(&motion, .zero, frames: 1)
        #expect(Self.run(&motion, Self.right, frames: 30).count == 2)
    }

    @Test func firstPersonDoesNotChangeTheKeptDirection() {
        var motion = PlayerFootMotion()
        _ = Self.run(&motion, -Self.forward, frames: 20, isThirdPerson: false)
        _ = Self.run(&motion, .zero, frames: 1, isThirdPerson: false)
        #expect(Self.run(&motion, Self.forward, frames: 30).isEmpty)
    }

    @Test func rootMotionIsWhereTheRampGoesOnFrom() {
        var motion = PlayerFootMotion()
        _ = Self.run(&motion, Self.forward, frames: 60)
        motion.override(SIMD2(0, 100))
        _ = Self.run(&motion, Self.forward, frames: 1)
        #expect(abs(motion.velocity.y - (100 + 370 * 4 / 60)) < 0.1)
    }
}
