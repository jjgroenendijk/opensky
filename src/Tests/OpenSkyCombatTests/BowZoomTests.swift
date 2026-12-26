// The bow zoom rule: block while aiming zooms with Eagle Eye, Slow Time blocks the start,
// and `bowZoomStop` holds it off until block comes up.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import Testing

struct BowZoomTests {
    private static let aiming = BowZoomInput(blockHeld: true, aiming: true, amount: 0.6)

    @Test func blockWhileAimingZoomsOnlyWithThePerk() {
        var zoom = BowZoom()
        zoom.update(Self.aiming, dt: 1 / 60)
        #expect(zoom.isZoomed)
        var noPerk = Self.aiming
        noPerk.amount = 0
        zoom.update(noPerk, dt: 1 / 60)
        #expect(!zoom.isZoomed)
    }

    @Test func slowTimeBlocksTheStartButNotARunningZoom() {
        var slowed = Self.aiming
        slowed.timeIsSlowed = true
        var zoom = BowZoom()
        zoom.update(slowed, dt: 1 / 60)
        #expect(!zoom.isZoomed)
        zoom.update(Self.aiming, dt: 1 / 60)
        zoom.update(slowed, dt: 1 / 60)
        #expect(zoom.isZoomed)
    }

    @Test func noStaminaOrNoAimEndsTheZoom() {
        var zoom = BowZoom()
        zoom.update(Self.aiming, dt: 1 / 60)
        var tired = Self.aiming
        tired.hasStamina = false
        zoom.update(tired, dt: 1 / 60)
        #expect(!zoom.isZoomed)
        zoom.update(Self.aiming, dt: 1 / 60)
        var lowered = Self.aiming
        lowered.aiming = false
        zoom.update(lowered, dt: 1 / 60)
        #expect(!zoom.isZoomed)
    }

    @Test func aStopHoldsUntilBlockComesUp() {
        var zoom = BowZoom()
        zoom.update(Self.aiming, dt: 1 / 60)
        zoom.stop()
        zoom.update(Self.aiming, dt: 1 / 60)
        #expect(!zoom.isZoomed)
        zoom.update(BowZoomInput(aiming: true, amount: 0.6), dt: 1 / 60)
        zoom.update(Self.aiming, dt: 1 / 60)
        #expect(zoom.isZoomed)
    }

    /// The game's times: half in after 0.18 s, 90% in after 0.35 s, half out after 0.08 s.
    @Test func theWeightEasesInAndOut() {
        var zoom = BowZoom()
        func frames(_ input: BowZoomInput, until isDone: (Float) -> Bool) -> Int {
            var count = 0
            while !isDone(zoom.weight), count < 600 {
                zoom.update(input, dt: 1 / 60)
                count += 1
            }
            return count
        }
        #expect((10 ... 12).contains(frames(Self.aiming) { $0 >= 0.3 }))
        #expect((9 ... 11).contains(frames(Self.aiming) { $0 >= 0.54 }))
        _ = frames(Self.aiming) { $0 >= 0.599 }
        #expect((4 ... 6).contains(frames(BowZoomInput(aiming: true, amount: 0.6)) { $0 <= 0.3 }))
        zoom.update(BowZoomInput(), dt: 1 / 60)
        #expect(zoom.weight == 0)
    }
}
