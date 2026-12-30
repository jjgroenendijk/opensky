// The rain occlusion view: along the fall, ahead of the camera, on its own grid.

@testable import OpenSkyRenderCore
import simd
import Testing

struct PrecipitationOcclusionViewTests {
    private static let camera = SIMD3<Float>(1000, -2000, 500)
    private static let side: Float = 4096

    private func view(
        camera: SIMD3<Float> = Self.camera, velocity: SIMD3<Float> = SIMD3(0, 0, -800)
    ) -> PrecipitationOcclusionView {
        PrecipitationOcclusionView(
            camera: camera, forward: SIMD3(1, 0, 0), velocity: velocity, side: Self.side
        )
    }

    private func project(_ world: SIMD3<Float>, _ view: PrecipitationOcclusionView)
        -> SIMD3<Float>
    {
        let clip = view.matrix * SIMD4(world, 1)
        return SIMD3(clip.x, clip.y, clip.z)
    }

    @Test func straightRainLooksDownWithEastAndNorthBeside() {
        let axes = view().axes
        #expect(axes.columns.0 == SIMD3(1, 0, 0))
        #expect(axes.columns.1 == SIMD3(0, 1, 0))
        #expect(axes.columns.2 == SIMD3(0, 0, -1))
        #expect(view(velocity: .zero).axes == axes)
        #expect(view(velocity: SIMD3(.nan, 0, 0)).axes == axes)
    }

    /// The middle lies half a side ahead of the camera, within one 32-unit step.
    @Test func theViewSitsAheadOfTheCamera() {
        let middle = project(Self.camera + SIMD3(Self.side / 2, 0, 0), view())
        #expect((0 ..< 0.02).contains(middle.x))
        #expect((0 ..< 0.02).contains(middle.y))
        #expect(abs(middle.z - 0.5) < 0.01)
    }

    @Test func theEyeMovesInStepsAlongItsOwnAxes() {
        let slanted = SIMD3<Float>(300, -100, -800)
        let eye = view(velocity: slanted).eye
        let step = Self.side / 128
        for axis in 0 ..< 3 {
            #expect((eye[axis] / step).rounded() == eye[axis] / step)
        }
        let start = SIMD3<Float>(16, 16, 16)
        #expect(view(camera: start).eye == view(camera: start + SIMD3(1, 1, 1)).eye)
        #expect(view(camera: start).eye != view(camera: start + SIMD3(33, 0, 0)).eye)
    }

    /// A drop's whole path lies on one texel, however flat it falls.
    @Test(arguments: [SIMD3<Float>(300, -100, -1900), SIMD3(500, 0, -100), SIMD3(0, 500, 0)])
    func aPathStaysOnOneTexel(velocity: SIMD3<Float>) {
        let view = view(velocity: velocity)
        let ground = Self.camera + SIMD3(200, 50, -100)
        let low = project(ground, view)
        let high = project(ground - simd_normalize(velocity) * 1500, view)
        #expect(simd_distance(SIMD2(low.x, low.y), SIMD2(high.x, high.y)) < 1e-3)
        #expect(high.z < low.z)
    }
}
