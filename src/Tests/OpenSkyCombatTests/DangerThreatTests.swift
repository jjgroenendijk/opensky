// Which threats an actor notices, and which touch it
// (docs/skyrim/ai/danger-avoidance.md#when-a-threat-counts-for-an-actor).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd
import Testing

struct DangerThreatTests {
    /// Stands at the origin and looks along +X.
    private static func body(yaw: Float = 0) -> DangerBody {
        DangerBody(key: .generated(1), feet: .zero, yaw: yaw, radius: 18, height: 128)
    }

    private static func shot(
        from position: SIMD3<Float>, velocity: SIMD3<Float>, by shooter: UInt64 = 2
    ) -> DangerThreat {
        DangerThreat(
            id: .shot(1), source: .generated(shooter), position: position, velocity: velocity,
            damage: 10, radius: 0
        )
    }

    private static func hits(
        _ threat: DangerThreat, moving velocity: SIMD3<Float> = .zero, seconds: Float = 1
    ) -> Bool {
        threat.hits(body(), on: .moving(from: .zero, velocity: velocity, seconds: seconds))
    }

    @Test func onlyAShotThatArrivesInTimeHits() {
        #expect(Self.hits(Self.shot(from: SIMD3(900, 0, 64), velocity: SIMD3(-1000, 0, 0))))
        let far = Self.shot(from: SIMD3(1100, 0, 64), velocity: SIMD3(-1000, 0, 0))
        #expect(!Self.hits(far))
        #expect(Self.hits(far, moving: SIMD3(100, 0, 0)))
        #expect(Self.hits(far, seconds: 2))
    }

    @Test func theOwnShotAndOneThatFliesAwayAreNone() {
        let away = Self.shot(from: SIMD3(100, 0, 64), velocity: SIMD3(1000, 0, 0))
        #expect(!Self.hits(away))
        let own = Self.shot(from: SIMD3(100, 0, 64), velocity: SIMD3(-1000, 0, 0), by: 1)
        #expect(!Self.hits(own))
    }

    @Test func aThreatAtRestIsNone() {
        #expect(!Self.hits(Self.shot(from: SIMD3(20, 0, 64), velocity: .zero)))
    }

    /// The body is 18 units wide and the path 16, so 30 units beside it touches and 40 does not.
    @Test func thePathMustTouchTheBody() {
        for (side, isDanger) in [(Float(30), true), (40, false)] {
            let shot = Self.shot(from: SIMD3(500, side, 64), velocity: SIMD3(-1000, 0, 0))
            #expect(Self.hits(shot) == isDanger)
        }
        var cone = Self.shot(from: SIMD3(500, 40, 64), velocity: SIMD3(-1000, 0, 0))
        cone.growth = 0.1
        #expect(Self.hits(cone))
    }

    @Test func aShotFromBehindIsNotNoticed() {
        let shot = Self.shot(from: SIMD3(500, 0, 64), velocity: SIMD3(-1000, 0, 0))
        #expect(shot.isNoticed(by: Self.body(yaw: 59 * .pi / 180)))
        #expect(!shot.isNoticed(by: Self.body(yaw: 61 * .pi / 180)))
    }

    /// A flame reaches as far as its range, but only that of a moving caster counts.
    @Test func aFlameCountsWhenItsCasterComesNearer() {
        var flame = Self.shot(from: SIMD3(400, 0, 64), velocity: SIMD3(-50, 0, 0))
        flame.reach = SIMD3(-390, 0, 0)
        #expect(Self.hits(flame))
        flame.reach = SIMD3(-200, 0, 0)
        #expect(!Self.hits(flame))
        flame.reach = SIMD3(-320, 0, 0)
        #expect(Self.hits(flame), "the caster brings the tip 50 units nearer")
        var still = Self.shot(from: SIMD3(400, 0, 64), velocity: .zero)
        still.reach = SIMD3(-390, 0, 0)
        #expect(!Self.hits(still))
    }

    /// The path turns away at 100 units, so the walker misses the shot that crosses further on.
    @Test func aWalkerIsFollowedAlongTheBendsOfItsPath() {
        let shot = Self.shot(from: SIMD3(300, 300, 64), velocity: SIMD3(0, -300, 0))
        let straight = DangerTrack.path(
            from: .zero, through: [SIMD3(600, 0, 0)], speed: 300, seconds: 1
        )
        let bent = DangerTrack.path(
            from: .zero, through: [SIMD3(100, 0, 0), SIMD3(100, -500, 0)], speed: 300, seconds: 1
        )
        // The shot moves toward the walker's place of now only when it also flies to its left.
        var toward = shot
        toward.velocity = SIMD3(-1, -300, 0)
        #expect(toward.hits(Self.body(), on: straight))
        #expect(!toward.hits(Self.body(), on: bent))
        #expect(bent.end.map { simd_distance($0, SIMD3(100, -200, 0)) < 0.1 } == true)
    }

    @Test func aWalkerStandsAtTheEndOfItsPath() {
        let track = DangerTrack.path(
            from: .zero, through: [.zero, SIMD3(100, 0, 0)], speed: 200, seconds: 2
        )
        #expect(track.end == SIMD3(100, 0, 0))
        let still = DangerTrack.path(
            from: .zero, through: [SIMD3(100, 0, 0)], speed: 0, seconds: 1
        )
        #expect(still == .standing(at: .zero, seconds: 1))
    }
}
