// Whom a touch spell reaches: the arc, the gap between the bodies, and the smallest angle
// (docs/skyrim/magic/spell-delivery.md#touch).

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyPhysics
import Testing

struct SpellTouchTests {
    private static func key(_ id: UInt64) -> ReferenceKey {
        .generated(id)
    }

    private static func body(_ id: UInt64, at x: Float, _ y: Float) -> MeleeTarget {
        var body = MeleeTarget(key: key(id), feet: SIMD3(x, y, 0))
        body.bodyRadius = 20
        return body
    }

    private func touch(touchesDead: Bool = true) -> SpellTouch {
        SpellTouch(body: Self.body(0, at: 0, 0), facing: 0, reach: 96, touchesDead: touchesDead)
    }

    @Test func theSmallestAngleWinsNotTheNearest() {
        let near = Self.body(1, at: 50, 20)
        let ahead = Self.body(2, at: 120, 0)
        #expect(touch().order([near, ahead]) == [Self.key(2), Self.key(1)])
    }

    /// The gap is 136 less both radii of 20: exactly the 96 units of a Nord.
    @Test func theReachIsMeasuredBetweenTheBodies() {
        #expect(touch().order([Self.body(1, at: 136, 0)]) == [Self.key(1)])
        #expect(touch().order([Self.body(1, at: 137, 0)]).isEmpty)
    }

    /// 45 degrees to the side: too far for the living, near enough for a corpse.
    @Test func aCorpseHasAWiderArcAndOnlyThePlayerTouchesIt() {
        var target = Self.body(1, at: 60, 60)
        #expect(touch().order([target]).isEmpty)
        target.isDead = true
        #expect(touch().order([target]) == [Self.key(1)])
        #expect(touch(touchesDead: false).order([target]).isEmpty)
    }
}
