// Whether a projectile in flight is a danger a ward is raised for.

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import simd
import Testing

struct CombatShotThreatTests {
    /// Stands at the origin and looks along +X.
    private static func body(
        yaw: Float = 0, velocity: SIMD3<Float> = .zero
    ) -> CombatShotThreat.Body {
        CombatShotThreat.Body(
            key: .generated(1), feet: .zero, yaw: yaw, radius: 18, height: 128,
            velocity: velocity
        )
    }

    private static func shot(
        from position: SIMD3<Float>, velocity: SIMD3<Float>, by shooter: UInt64 = 2
    ) -> CombatShotThreat {
        CombatShotThreat(
            shooter: .generated(shooter), position: position, velocity: velocity, radius: 0
        )
    }

    @Test func onlyAShotThatArrivesWithinASecondThreatens() {
        let near = Self.shot(from: SIMD3(900, 0, 64), velocity: SIMD3(-1000, 0, 0))
        #expect(near.threatens(Self.body()))
        let far = Self.shot(from: SIMD3(1100, 0, 64), velocity: SIMD3(-1000, 0, 0))
        #expect(!far.threatens(Self.body()))
        #expect(far.threatens(Self.body(velocity: SIMD3(100, 0, 0))))
    }

    @Test func theOwnShotAndOneThatFliesAwayAreNone() {
        let away = Self.shot(from: SIMD3(100, 0, 64), velocity: SIMD3(1000, 0, 0))
        #expect(!away.threatens(Self.body()))
        let own = Self.shot(from: SIMD3(100, 0, 64), velocity: SIMD3(-1000, 0, 0), by: 1)
        #expect(!own.threatens(Self.body()))
    }

    /// The body is 18 units wide and the path 16, so 30 units beside it touches and 40 does not.
    @Test func thePathMustTouchTheBody() {
        for (side, isDanger) in [(Float(30), true), (40, false)] {
            let shot = Self.shot(from: SIMD3(500, side, 64), velocity: SIMD3(-1000, 0, 0))
            #expect(shot.threatens(Self.body()) == isDanger)
        }
        var cone = Self.shot(from: SIMD3(500, 40, 64), velocity: SIMD3(-1000, 0, 0))
        cone.growth = 0.1
        #expect(cone.threatens(Self.body()))
    }

    @Test func aShotFromBehindIsNotSeen() {
        let shot = Self.shot(from: SIMD3(500, 0, 64), velocity: SIMD3(-1000, 0, 0))
        #expect(shot.threatens(Self.body(yaw: 59 * .pi / 180)))
        #expect(!shot.threatens(Self.body(yaw: 61 * .pi / 180)))
    }

    /// A flame reaches as far as its range, but only that of a moving caster counts.
    @Test func aFlameCountsWhenItsCasterComesNearer() {
        var flame = Self.shot(from: SIMD3(400, 0, 64), velocity: SIMD3(-50, 0, 0))
        flame.flame = SIMD3(-390, 0, 0)
        #expect(flame.threatens(Self.body()))
        flame.flame = SIMD3(-200, 0, 0)
        #expect(!flame.threatens(Self.body()))
        var still = Self.shot(from: SIMD3(400, 0, 64), velocity: .zero)
        still.flame = SIMD3(-390, 0, 0)
        #expect(!still.threatens(Self.body()))
    }
}
