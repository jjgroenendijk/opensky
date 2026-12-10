import OpenSkyFormatsCore
@testable import OpenSkyRendering
import simd
import Testing

struct ReflectionDepthPlanesTests {
    @Test func thePlanesComeBackFromAPerspectiveProjection() {
        let projection = MatrixMath.perspective(
            fovYRadians: 1.2, aspectRatio: 1.6, nearZ: 15, farZ: 350_000
        )
        let planes = Renderer.depthPlanes(projection)
        #expect(abs(planes.near - 15) < 0.01)
        #expect(abs(planes.far - 350_000) / 350_000 < 1e-2)
    }
}
