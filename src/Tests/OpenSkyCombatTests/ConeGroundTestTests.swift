// The look below a cone: its clock, the ray length, and whether it marks the ground or
// splashes the water.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import simd
import Testing

struct ConeGroundTestTests {
    private static let settings = MagicWorldSettings.vanilla
    private static let look = ConeLook(center: SIMD3(0, 0, 300), radius: 70)

    @Test func theTestRunsEachTimeTheClockReachesTheTimer() {
        var clock: Float = 0
        #expect(!ConeGroundTest.advance(&clock, by: 0.1, settings: Self.settings))
        #expect(ConeGroundTest.advance(&clock, by: 0.05, settings: Self.settings))
        #expect(clock == 0)
    }

    /// The ray is the setting plus the radius in physics units.
    @Test func theRayAddsTheRadiusInPhysicsUnits() {
        let length = ConeGroundTest.rayLength(settings: Self.settings, radius: 69.991_25)
        #expect(abs(length - 193) < 0.001)
    }

    @Test func groundNearerThanTheWaterTakesTheMark() {
        let ground = ConeGround(distance: 100, reference: nil, material: FormID(0x55))
        let mark = ConeGroundTest.mark(
            Self.look, ground: ground, waterHeight: 150, settings: Self.settings
        )
        guard case let .ground(impact) = mark else {
            Issue.record("expected a ground mark")
            return
        }
        #expect(impact.position == SIMD3(0, 0, 200))
        #expect(impact.material == FormID(0x55))
    }

    /// With no ground nearer, near water gets a splash sized by the height and the radius.
    @Test func nearWaterGetsASplash() {
        let ground = ConeGround(distance: 180, reference: nil, material: nil)
        let mark = ConeGroundTest.mark(
            Self.look, ground: ground, waterHeight: 204, settings: Self.settings
        )
        let size = Float(96) / 192 * 70 / 69.991_25 * 100
        guard case let .splash(position, splashSize) = mark else {
            Issue.record("expected a splash")
            return
        }
        #expect(position == SIMD3(0, 0, 204))
        #expect(abs(splashSize - size) < 0.01)
    }

    /// Water above the cone splashes like water below it.
    @Test func nearWaterAboveTheConeSplashesToo() {
        func size(_ height: Float) -> Float? {
            let mark = ConeGroundTest.mark(
                Self.look, ground: nil, waterHeight: height, settings: Self.settings
            )
            guard case let .splash(_, size) = mark else { return nil }
            return size
        }
        #expect(size(350) != nil)
        #expect(size(350) == size(250))
        #expect(size(700) == nil)
    }

    /// The splash value picks the weight, and the weight picks the scale.
    @Test(arguments: [
        (Float(50), SplashWeight.heavy, Float(1)), (25, .medium, 0.75), (10, .light, 0.4),
        (2, .silent, 1)
    ])
    func aConeSplashIsWeighedByItsSize(size: Float, weight: SplashWeight, scale: Float) {
        let splash = WaterImpacts.coneSplash(at: .zero, size: size, settings: .vanilla)
        #expect(splash.kind == .cone)
        #expect(splash.weight == weight)
        #expect(splash.scale == scale)
        #expect(splash.source == nil)
    }

    @Test func farWaterAndNoGroundLeaveNothing() {
        #expect(ConeGroundTest.mark(
            Self.look, ground: nil, waterHeight: 0, settings: Self.settings
        ) == nil)
    }
}
