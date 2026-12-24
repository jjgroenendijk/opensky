// The movie quad: it covers the whole frame, and its uv leaves 0 to 1 where the
// letterbox bars are, so the shader draws them black.

@testable import OpenSkyRendering
import OpenSkyShaderTypes
import simd
import Testing

struct MovieLayerTests {
    @Test
    func aWidePictureOnATallerFrameGetsBarsAboveAndBelow() {
        let vertices = MovieLayer.vertices(
            picture: SIMD2(1920, 1080), target: SIMD2(1600, 1200), fullRange: false
        )
        #expect(vertices.count == MovieLayer.verticesPerQuad)
        let us = vertices.map(\.uv.x)
        let vs = vertices.map(\.uv.y)
        #expect(us.min() == 0 && us.max() == 1)
        // The picture fills 900 of 1200 rows, so the uv runs 1200 / 900 of its height.
        #expect(abs((vs.max() ?? 0) - (vs.min() ?? 0) - 4.0 / 3.0) < 1e-5)
        #expect(abs((vs.min() ?? 0) + 1.0 / 6.0) < 1e-5)
        #expect(vertices.allSatisfy { $0.color.x == 0 })
    }

    /// A frame wider than the picture: the picture fills the width, and its top and bottom
    /// are cut off.
    @Test
    func aLetterboxedPictureFillsAWideFrame() {
        let vertices = MovieLayer.vertices(
            picture: SIMD2(1600, 900), target: SIMD2(3200, 1200), fullRange: false
        )
        let us = vertices.map(\.uv.x)
        let vs = vertices.map(\.uv.y)
        #expect(us.min() == 0 && us.max() == 1)
        #expect(abs((vs.max() ?? 0) - (vs.min() ?? 0) - 2.0 / 3.0) < 1e-5)
    }

    @Test
    func withoutLetterboxThePictureFillsTheHeightInItsShape() {
        let tall = MovieLayer.vertices(
            picture: SIMD2(1600, 900), target: SIMD2(800, 900), fullRange: true, letterbox: false
        )
        #expect(tall.map(\.uv.y).min() == 0 && tall.map(\.uv.y).max() == 1)
        #expect(tall.map(\.uv.x).min() == 0.25 && tall.map(\.uv.x).max() == 0.75)
        #expect(tall.allSatisfy { $0.color.x == 1 })
        let wide = MovieLayer.vertices(
            picture: SIMD2(1600, 900), target: SIMD2(3200, 900), fullRange: true, letterbox: false
        )
        #expect(wide.map(\.uv.x).min() == -0.5 && wide.map(\.uv.x).max() == 1.5)
    }
}
