// How a clip and its correction carry an actor (docs/skyrim/ai/path-animations.md).

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsAnimation
import OpenSkyWorldInterface
import simd
import Testing

struct ClipMotionTests {
    private static let origin = ClipPlace(position: .zero, yaw: 0)

    /// The page's example: 40 units to the side of a seat, with a clip of 1.77 s.
    @Test func aFurnitureEntryCorrectsItsPlaceAlongTheCurve() {
        let motion = ClipMotion(
            PathClipFixture.track(seconds: 1.77), from: Self.origin,
            to: ClipPlace(position: SIMD2(0, 40), yaw: 0), flow: nil
        )
        for (time, moved) in [(0.42, 6.3), (0.83, 19.8), (1.67, 40), (1.77, 40)] {
            let place = motion.place(at: Float(time)).position
            #expect(abs(place.y - Float(moved)) < 0.2, "\(time) s: \(place)")
        }
    }

    /// The page's example: a person faces west and leaves to the north. The clip travels 35.9
    /// right and 10.6 back; the path point lies 37.5 to the north.
    @Test func aStartAnimationTravelsStraightToItsPlace() {
        let track = PathClipFixture.track(travel: SIMD2(35.9, -10.6), turn: -.pi / 2)
        var motion = ClipMotion(
            track, from: ClipPlace(position: .zero, yaw: .pi),
            to: ClipPlace(position: SIMD2(0, 37.5), yaw: .pi / 2),
            flow: ClipMotion.Flow(endVelocity: SIMD2(0, 80))
        )
        for time in stride(from: Float(0.1), through: 1, by: 0.1) {
            #expect(abs(motion.place(at: time).position.x) < 0.1)
        }
        // The clip ends at 37.4 units a second; 80 is more than 20% off.
        #expect(abs(motion.endSpeed - 37.4) < 0.1)
        var walked = SIMD2<Float>.zero
        var yaw: Float = .pi
        while !motion.isFinished {
            let (step, turned) = motion.advance(by: 0.07)
            walked += step
            yaw = turned
        }
        #expect(simd_distance(walked, SIMD2(0, 37.5)) < 0.01)
        #expect(abs(yaw - .pi / 2) < 0.001)
    }

    /// A clip that turns evenly to its end stops there at rest, and one that starts with the
    /// actor's turn keeps its rate.
    @Test func theTurnBlendsTheRatesAtBothEnds() {
        let track = PathClipFixture.track(turn: 1)
        let motion = ClipMotion(
            track, from: Self.origin, to: ClipPlace(position: .zero, yaw: 1.2),
            flow: ClipMotion.Flow(startTurnRate: 3)
        )
        func rate(_ time: Float) -> Float {
            (motion.place(at: time + 0.001).yaw - motion.place(at: time).yaw) / 0.001
        }
        #expect(abs(rate(0) - 3) < 0.05)
        #expect(abs(rate(0.95)) < 0.01, "the last 0.1 s stand still")
        #expect(abs(motion.place(at: 1).yaw - 1.2) < 1e-4)
    }

    /// `PathTweenerEnd` ends the correction before the clip.
    @Test func theCorrectionEndsAtItsTrigger() {
        var root = PathClipFixture.track(seconds: 2).motion
        root.tweenEnd = 1
        let motion = ClipMotion(
            ClipTrack(root), from: Self.origin,
            to: ClipPlace(position: SIMD2(8, 0), yaw: 0), flow: nil
        )
        #expect(motion.place(at: 0.5).position.x == 4)
        #expect(motion.place(at: 1).position.x == 8)
    }

    /// The actor's scale grows the travel, not the turn; the clip's +X is the actor's right.
    @Test func aTrackScalesAndMirrors() {
        let track = PathClipFixture.track(travel: SIMD2(10, 30), turn: 0.5)
        let large = ClipTrack(track.motion, scale: 2)
        #expect(large.travel == SIMD2(20, 60))
        #expect(abs(large.turn - 0.5) < 1e-5)
        let end = Self.origin.end(of: track)
        #expect(simd_distance(end.position, SIMD2(30, -10)) < 1e-4)
        let mirrored = ClipTrack(track.motion.mirrored)
        #expect(mirrored.travel == SIMD2(-10, 30))
        #expect(abs(mirrored.turn + 0.5) < 1e-5)
    }
}
