// The first-person eye spring with synthetic steps. No game assets.

import OpenSkyFormatsCore
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import simd
import Testing

struct FirstPersonEyeSpringTests {
    private static let dt: Float = 1 / 60

    @Test
    func aStepUpLeavesTheDecayedStepAsOffset() {
        var spring = FirstPersonEyeSpring()
        _ = spring.follow(.zero, dt: Self.dt, isFading: false)
        let first = spring.follow([0, 0, 20], dt: Self.dt, isFading: false).z
        let left = -20 * powf(0.001, Self.dt)
        #expect(abs(first - left) < 1e-4)
        // The next frame adds 0.6 of the trailing point's last movement, 20 + left units.
        let second = spring.follow([0, 0, 20], dt: Self.dt, isFading: false).z
        #expect(abs(second - (left * powf(0.001, Self.dt) + 0.6 * (left + 20))) < 1e-3)
        for _ in 0 ..< 60 {
            _ = spring.follow([0, 0, 20], dt: Self.dt, isFading: false)
        }
        #expect(abs(spring.offset.z) < 0.1)
    }

    @Test
    func aTeleportSnaps() {
        var spring = FirstPersonEyeSpring()
        _ = spring.follow(.zero, dt: Self.dt, isFading: false)
        #expect(spring.follow([0, 0, 301], dt: Self.dt, isFading: false) == .zero)
        #expect(spring.follow([0, 0, 301], dt: Self.dt, isFading: false) == .zero)
    }

    /// A frame with no time keeps the gap and forgets the movement.
    @Test
    func aFrameWithoutTimeKeepsTheOffset() {
        var spring = FirstPersonEyeSpring()
        _ = spring.follow(.zero, dt: Self.dt, isFading: false)
        #expect(spring.follow([0, 0, 5], dt: 0, isFading: false) == [0, 0, -5])
    }

    @Test
    func aMountOrALinkFadesTheSpringAndItComesBackAtTheSameRate() {
        var spring = FirstPersonEyeSpring()
        _ = spring.follow(.zero, dt: 0.5, isFading: true)
        #expect(abs(spring.weight - 0.25) < 1e-5)
        _ = spring.follow(.zero, dt: 0.5, isFading: true)
        #expect(spring.weight == 0)
        #expect(spring.follow([0, 0, 5], dt: Self.dt, isFading: true) == .zero)
        _ = spring.follow([0, 0, 5], dt: 0.5, isFading: false)
        #expect(abs(spring.weight - 0.75) < 1e-5)
    }

    /// 20 units a frame is 1200 a second. The trailing point reaches that after some frames.
    @Test
    func aFastBodyFadesTheSpringLittleByLittle() {
        var spring = FirstPersonEyeSpring()
        for frame in 0 ..< 30 {
            _ = spring.follow([Float(frame) * 20, 0, 0], dt: Self.dt, isFading: false)
        }
        #expect(spring.weight > 0 && spring.weight < 1)
        #expect(spring.offset.x < 0)
        for frame in 30 ..< 60 {
            _ = spring.follow([Float(frame) * 20, 0, 0], dt: Self.dt, isFading: false)
        }
        #expect(spring.weight == 0)
    }

    @Test
    func theEyeIsTheCameraBoneOnTheBodyRoot() {
        let root = MatrixMath.translation(SIMD3<Float>(10, 20, 30))
        let eye = FirstPersonCamera.eyePosition(root: root, cameraBone: nil)
        #expect(eye == [10, 20, 150.5])
        let bone = MatrixMath.translation(SIMD3<Float>(0, 0, 100))
        #expect(FirstPersonCamera.eyePosition(root: root, cameraBone: bone) == [10, 20, 130])
    }

    /// A reset drops the trail, so the next frame shows the body's own eye.
    @Test
    func aResetSnapsTheEyeToTheBody() {
        var spring = FirstPersonEyeSpring()
        _ = spring.follow(.zero, dt: Self.dt, isFading: false)
        _ = spring.follow([4, 0, 0], dt: Self.dt, isFading: false)
        #expect(spring.offset != .zero)
        spring.reset()
        #expect(spring.offset == .zero)
        #expect(spring.follow([40, 0, 0], dt: Self.dt, isFading: false) == .zero)
    }
}
