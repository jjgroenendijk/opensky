// The touch stick's value and its ring.

@testable import OpenSkyMenus
import simd
import Testing

struct TouchStickTests {
    private static let centre = SIMD2<Float>(100, 300)

    private static func stick(movedBy offset: SIMD2<Float>) -> TouchStick {
        var stick = TouchStick(centre: centre)
        stick.move(to: centre + offset)
        return stick
    }

    @Test func aThumbThatRestsDoesNotMove() {
        let inside = TouchStick.radius * TouchStick.deadZone * 0.9
        #expect(Self.stick(movedBy: SIMD2(inside, 0)).value == .zero)
        #expect(TouchStick(centre: Self.centre).value == .zero)
    }

    @Test func theRingIsFullSpeedForward() {
        let value = Self.stick(movedBy: SIMD2(0, -TouchStick.radius)).value
        #expect(simd_distance(value, SIMD2(0, 1)) < 0.001)
    }

    @Test func theSpeedGrowsFromTheDeadZone() {
        let edge = Self.stick(movedBy: SIMD2(TouchStick.radius * 0.16, 0)).value.x
        let half = Self.stick(movedBy: SIMD2(TouchStick.radius * 0.5, 0)).value.x
        #expect(edge > 0 && edge < 0.05)
        #expect(half > edge && half < 0.5)
    }

    @Test func theRingFollowsAThumbPastIt() {
        var stick = Self.stick(movedBy: SIMD2(200, 0))
        #expect(simd_distance(stick.centre, Self.centre + SIMD2(200 - TouchStick.radius, 0)) < 0.01)
        #expect(abs(simd_length(stick.value) - 1) < 0.001)
        // Half the ring back is already less than full speed.
        stick.move(to: Self.centre + SIMD2(200 - TouchStick.radius / 2, 0))
        #expect(stick.value.x < 0.6)
    }
}
