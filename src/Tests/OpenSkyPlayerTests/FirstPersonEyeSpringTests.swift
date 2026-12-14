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
        _ = spring.follow([0, 0, 120.5], dt: Self.dt, linked: false)
        let drawn = spring.follow([0, 0, 140.5], dt: Self.dt, linked: false)
        let left = -20 * powf(0.001, Self.dt)
        #expect(abs(spring.offset.z - left) < 1e-4)
        #expect(abs(drawn.z - (140.5 + left)) < 1e-4)
        // It eases in: still below the target after a frame, close after half a second.
        #expect(drawn.z < 140.5)
        var eye = drawn
        for _ in 0 ..< 30 {
            eye = spring.follow([0, 0, 140.5], dt: Self.dt, linked: false)
        }
        #expect(abs(eye.z - 140.5) < 1)
    }

    @Test
    func aTeleportOrAFastMoveSnaps() {
        var spring = FirstPersonEyeSpring()
        _ = spring.follow(.zero, dt: Self.dt, linked: false)
        #expect(spring.follow([0, 0, 400], dt: Self.dt, linked: false) == [0, 0, 400])
        // 9 units across the ground in a 60th of a second is 540 units a second.
        #expect(spring.follow([9, 0, 400], dt: Self.dt, linked: false) == [9, 0, 400])
    }

    @Test
    func aVehicleLinkTurnsTheSpringOffAndItComesBackAt1Point5ASecond() {
        var spring = FirstPersonEyeSpring()
        _ = spring.follow(.zero, dt: Self.dt, linked: true)
        #expect(spring.follow([0, 0, 5], dt: Self.dt, linked: true) == [0, 0, 5])
        #expect(spring.weight == 0)
        _ = spring.follow([0, 0, 5], dt: 0.5, linked: false)
        #expect(abs(spring.weight - 0.75) < 1e-5)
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
        _ = spring.follow(.zero, dt: Self.dt, linked: false)
        _ = spring.follow([4, 0, 0], dt: Self.dt, linked: false)
        #expect(spring.offset != .zero)
        spring.reset()
        #expect(spring.offset == .zero)
        #expect(spring.follow([40, 0, 0], dt: Self.dt, linked: false) == [40, 0, 0])
    }
}
