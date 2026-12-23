// The menu movie pacer: frames follow the movie's rate, and a stall is capped.

@testable import OpenSkyMenus
import Testing

struct MenuMovieFramePacerTests {
    @Test func framesFollowTheMovieRate() {
        var pacer = MenuMovieFramePacer()
        // Steps of 1/64 s at 32 frames a second are exact in binary.
        #expect(pacer.ticks(at: 10, frameRate: 32) == 0)
        #expect(pacer.ticks(at: 10.015625, frameRate: 32) == 0)
        #expect(pacer.ticks(at: 10.03125, frameRate: 32) == 1)
        #expect(pacer.ticks(at: 10.125, frameRate: 32) == 3)
    }

    @Test func aStallIsCappedAndARateOfZeroFallsBack() {
        var pacer = MenuMovieFramePacer()
        _ = pacer.ticks(at: 0, frameRate: 30)
        #expect(pacer.ticks(at: 5, frameRate: 30) == MenuMovieFramePacer.maximumTicks)
        #expect(pacer.ticks(at: 5.125, frameRate: 0) == 3)
        #expect(pacer.ticks(at: 4, frameRate: 30) == 0)
    }

    /// The HUD moves at most 1/24 s in one update: a stall of 5 s plays one 24 fps frame.
    @Test func aMaximumIntervalCapsOneCall() {
        var pacer = MenuMovieFramePacer()
        _ = pacer.ticks(at: 0, frameRate: 24, maximumInterval: 1.0 / 24)
        #expect(pacer.ticks(at: 5, frameRate: 24, maximumInterval: 1.0 / 24) == 1)
    }

    /// A clock that caps its own frame time sends all of its frames: 1/8 s at 64 is 8.
    @Test func aCappedClockLosesNoFrames() {
        var pacer = MenuMovieFramePacer()
        #expect(pacer.ticks(after: 0.125, frameRate: 64) == 8)
        #expect(pacer.ticks(after: 0.0078125, frameRate: 64) == 0)
        #expect(pacer.ticks(after: 0.0078125, frameRate: 64) == 1)
        #expect(pacer.ticks(after: 0.5, frameRate: 0) == 15)
    }
}
