// The stuck window: how much of the wanted move a walker may miss, and for how long.
// Rules: docs/skyrim/ai/failed-paths.md#the-stuck-check.

@testable import OpenSkyAIPackages
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCStuckCheckTests {
    private static let limits = NPCStuckCheck.Limits(radius: 20)

    /// Runs `frames` of 0.1 s that want 8 units and move by `moved`.
    private static func verdict(
        moving moved: SIMD3<Float>, wanting wanted: Float = 8, frames: Int = 15
    ) -> NPCStuckCheck.Verdict {
        var check = NPCStuckCheck()
        var last = NPCStuckCheck.Verdict.free
        for _ in 0 ..< frames {
            last = check.note(
                wanted: SIMD3(wanted, 0, 0), moved: moved, seconds: 0.1, limits: limits
            )
        }
        return last
    }

    @Test func aWalkerThatMissesMostOfItsMoveIsStuckAfterASecond() {
        #expect(Self.verdict(moving: .zero, frames: 9) == .free)
        #expect(Self.verdict(moving: .zero, frames: 12) == .stuck)
        #expect(Self.verdict(moving: SIMD3(0.7, 0, 0)) == .stuck)
        #expect(Self.verdict(moving: SIMD3(1, 0, 0)) == .free)
    }

    /// A sideways push misses the wanted place too.
    @Test func aWalkerPushedSidewaysBuildsUpAMiss() {
        #expect(Self.verdict(moving: SIMD3(4, 7, 0)) == .stuck)
    }

    @Test func aStandingWalkerIsNeverStuckAndASmallMoveIsItsOwnCase() {
        #expect(Self.verdict(moving: .zero, wanting: 0) == .free)
        #expect(Self.verdict(moving: .zero, wanting: 0.5) == .smallMove)
    }

    /// Free frames drop out after the window's length, so an old good walk hides nothing.
    @Test func theWindowSlidesAndClears() {
        var check = NPCStuckCheck()
        func note(_ moved: Float) -> NPCStuckCheck.Verdict {
            check.note(
                wanted: SIMD3(8, 0, 0), moved: SIMD3(moved, 0, 0), seconds: 0.1,
                limits: Self.limits
            )
        }
        for _ in 0 ..< 50 {
            #expect(note(8) == .free)
        }
        var held = 0
        while note(0) == .free, held < 100 {
            held += 1
        }
        #expect((16 ... 21).contains(held))
        check.clear()
        #expect(note(0) == .free)
    }

    /// Speeding up from 0 to 400 at 100 a second takes 4 s, in which it goes 800 units.
    @Test func aSlowRampAllowsMoreTime() {
        let limits = NPCStuckCheck.Limits(
            radius: 20, speed: 0, wantedSpeed: 400, rates: (100, 200)
        )
        #expect(limits.seconds == 4)
        #expect(limits.distance == 800)
        let slowing = NPCStuckCheck.Limits(
            radius: 20, speed: 400, wantedSpeed: 0, rates: (100, 200)
        )
        #expect(slowing.seconds == 2)
        #expect(slowing.distance == 400)
        #expect(Self.limits.seconds == 1)
        #expect(abs(Self.limits.distance - 13.2) < 0.001)
    }

    @Test func theZoneLiesOneRadiusBeyondTheWantedPlace() {
        let zone = NPCStuckCheck.zone(
            feet: SIMD3(0, 0, 10), wantedPlace: SIMD3(0, 8, 10), radius: 20
        )
        #expect(simd_distance(zone?.start ?? .zero, SIMD3(0, 28, 10)) < 0.001)
        #expect(zone?.radius == 20)
        #expect(zone?.cost == 32)
        #expect(NPCStuckCheck.zone(feet: .zero, wantedPlace: .zero, radius: 20) == nil)
    }
}
