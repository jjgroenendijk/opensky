// SceneCamera framing math: deterministic checks that
// the framing camera targets the bounds center, keeps the eye outside the
// box (south-west, above), and scales its distance with the bounds diagonal.

import OpenSkyFormatsESM
import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct SceneCameraTests {
    private let bounds = (
        min: SIMD3<Float>(-100, -200, 0),
        max: SIMD3<Float>(300, 400, 150)
    )

    @Test
    func demoMatchesDemoSceneConstants() {
        let camera = SceneCamera.demo
        #expect(camera.eye == DemoScene.cameraEye)
        #expect(camera.target == DemoScene.cameraTarget)
        #expect(camera.sunDirection == DemoScene.sunDirection)
        #expect(camera.sunColor == DemoScene.sunColor)
        #expect(camera.ambientColor == DemoScene.ambientColor)
    }

    @Test
    func framingTargetsBoundsCenter() {
        let camera = SceneCamera.framing(bounds: bounds)
        let center = (bounds.min + bounds.max) * 0.5
        #expect(camera.target == center)
    }

    @Test
    func framingEyeSitsSouthWestAboveOutsideBounds() {
        let camera = SceneCamera.framing(bounds: bounds)
        // South-west of and above the whole box — never inside it.
        #expect(camera.eye.x < bounds.min.x)
        #expect(camera.eye.y < bounds.min.y)
        #expect(camera.eye.z > bounds.max.z)
    }

    @Test
    func framingDistanceScalesWithDiagonal() {
        let doubled = (min: bounds.min * 2, max: bounds.max * 2)
        let single = SceneCamera.framing(bounds: bounds)
        let double = SceneCamera.framing(bounds: doubled)
        let singleDistance = simd_length(single.eye - single.target)
        let doubleDistance = simd_length(double.eye - double.target)
        #expect(abs(doubleDistance - 2 * singleDistance) < singleDistance * 1e-4)
    }

    @Test
    func framingDegenerateBoundsKeepMinimumDistance() {
        let point = SIMD3<Float>(10, 20, 30)
        let camera = SceneCamera.framing(bounds: (min: point, max: point))
        // Camera never collapses onto its target (near plane is 10 units).
        #expect(simd_length(camera.eye - camera.target) >= 64)
        #expect(camera.target == point)
    }

    @Test
    func framingReusesDemoLight() {
        let camera = SceneCamera.framing(bounds: bounds)
        #expect(camera.sunDirection == DemoScene.sunDirection)
        #expect(camera.sunColor == DemoScene.sunColor)
        #expect(camera.ambientColor == DemoScene.ambientColor)
    }

    @Test
    func framingFromADirectionPutsTheEyeOnThatSide() {
        let center = (bounds.min + bounds.max) * 0.5
        let camera = SceneCamera.framing(bounds: bounds, from: SIMD3(0, 1, 0), distance: 500)
        #expect(camera.target == center)
        #expect(camera.eye == center + SIMD3(0, 500, 0))
    }

    @Test
    func framingFromADirectionKeepsTheMinimumDistance() {
        let camera = SceneCamera.framing(bounds: bounds, from: SIMD3(1, 0, 0), distance: 1)
        #expect(simd_distance(camera.eye, camera.target) == 64)
    }

    /// A record heading of 0 faces +y and grows clockwise, so a quarter turn faces +x.
    @Test(arguments: [
        (heading: Float(0), facing: SIMD3<Float>(0, 1, 0)),
        (heading: Float.pi / 2, facing: SIMD3<Float>(1, 0, 0)),
        (heading: Float.pi, facing: SIMD3<Float>(0, -1, 0))
    ])
    func anArrivalFacesTheHeadingOfItsRecord(heading: Float, facing: SIMD3<Float>) {
        let position = SIMD3<Float>(10, 20, 30)
        let camera = SceneCamera.teleport(placement: PlacedReference.Placement(
            position: position, rotation: SIMD3(0, 0, heading)
        ))
        #expect(simd_distance(camera.target - camera.eye, facing) < 0.001)
        #expect(camera.walkFeetPosition == position)
    }
}
