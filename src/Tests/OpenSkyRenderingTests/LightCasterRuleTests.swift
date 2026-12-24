// Which shapes cast from a hemisphere or omni light
// (docs/skyrim/rendering/shadows.md#what-casts-into-a-paraboloid-view).

@testable import OpenSkyRendering
import Testing

struct LightCasterRuleTests {
    private static func shape(
        seeThrough: Bool = false, distant: Bool = false, effect: Bool = false, alpha: Float = 1
    ) -> LightCasterShape {
        LightCasterShape(
            isSeeThrough: seeThrough, isDistantLOD: distant, isEffect: effect, alpha: alpha
        )
    }

    @Test func onlyASolidShapeOfTheNearWorldCasts() {
        #expect(Self.shape().casts)
        #expect(!Self.shape(seeThrough: true).casts)
        #expect(!Self.shape(distant: true).casts)
        #expect(!Self.shape(effect: true).casts)
        #expect(!Self.shape(alpha: 0.9).casts)
    }

    /// The sun takes an instance until it is gone; a paraboloid view only a whole one.
    @Test func aHalfFadedInstanceCastsOnlyFromTheSun() {
        func casts(_ distance: Float?, _ other: Float, paraboloid: Bool) -> Bool {
            LightCasterRule.casts(distance: distance, others: [0, other], isParaboloid: paraboloid)
        }
        #expect(casts(0, 0, paraboloid: true))
        #expect(!casts(0.5, 0, paraboloid: true))
        #expect(!casts(0, 0.5, paraboloid: true))
        #expect(casts(0.5, 0.5, paraboloid: false))
        #expect(!casts(nil, 0, paraboloid: false))
        #expect(!casts(0, 1, paraboloid: false))
    }
}
