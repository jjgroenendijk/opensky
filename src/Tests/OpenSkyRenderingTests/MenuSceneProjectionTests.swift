// A menu scene's view without perspective, as the local map draws.

import OpenSkyRendering
import Testing

struct MenuSceneProjectionTests {
    /// Looking straight down over a 4000-unit view: a point 1000 units east sits a quarter
    /// of the way right of the centre, at every height.
    @Test @MainActor
    func anOrthographicViewKeepsSizesAtEveryHeight() throws {
        var scene = MenuScene(
            eye: SIMD3(0, -1, 5000), target: SIMD3(0, 0, 0), up: SIMD3(0, 0, 1),
            fovYRadians: 1
        )
        scene.orthographicWidth = 4000
        let low = try #require(scene.screenPoint(SIMD3(1000, 0, 0), aspectRatio: 2))
        let high = try #require(scene.screenPoint(SIMD3(1000, 0, 4000), aspectRatio: 2))
        #expect(abs(low.x - 0.75) < 1e-4)
        #expect(abs(high.x - 0.75) < 1e-4)
        let north = try #require(scene.screenPoint(SIMD3(0, 500, 0), aspectRatio: 2))
        #expect(abs(north.y - 0.25) < 1e-3)
    }
}
