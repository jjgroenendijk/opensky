// The local map's view over the loaded bounds: its width, zoom, pan, and the interior margin.

import OpenSkyMenusInterface
import Testing

struct LocalMapCameraTests {
    /// Outside: 3 cells across (12288 units); half zoom shows 4000 + 0.5 * 8288 = 8144 units.
    @Test
    func theOpeningViewIsHalfWayToTheMinimumWidth() {
        let camera = LocalMapCamera(
            bounds: (min: SIMD3(0, 0, -500), max: SIMD3(12288, 12288, 3000)),
            interior: false, player: SIMD3(6000, 6000, 0)
        )
        #expect(camera.zoom == 0.5)
        #expect(camera.width == 8144)
        #expect(camera.height == 8144 * 0.5625)
        #expect(camera.centre == SIMD2(6000, 6000))
        #expect(camera.eye == SIMD3<Float>(6000, 6000, 43100))
    }

    /// A box 4200 units wide shows 4100 units at half zoom. Indoors the eye's height is
    /// added twice.
    @Test
    func aSmallInteriorKeepsTheMinimumWidth() {
        var camera = LocalMapCamera(
            bounds: (min: SIMD3(-2100, -2100, 0), max: SIMD3(2100, 2100, 300)),
            interior: true, player: SIMD3(50, 50, 0)
        )
        #expect(camera.minimum == SIMD2(-2100, -2100))
        #expect(camera.maximum == SIMD2(2100, 2100))
        #expect(camera.width == 4100)
        #expect(camera.eye.z == 300 + 80100)
        camera.zoom(by: -1)
        #expect(camera.zoom == 0)
        #expect(camera.width == 4200)
        camera.zoom(by: 5)
        #expect(camera.zoom == 1)
    }

    /// The centre keeps the view inside the bounds; a view wider than the bounds stays on
    /// their centre.
    @Test
    func panningStopsAtTheBoundsEdge() {
        var camera = LocalMapCamera(
            bounds: (min: SIMD3(0, 0, 0), max: SIMD3(12288, 12288, 0)),
            interior: false, player: SIMD3(0, 0, 0)
        )
        #expect(camera.centre.x == 4072)
        camera.pan(by: SIMD2(100_000, 0))
        #expect(camera.centre.x == 12288 - 4072)
        camera.zoom(by: -1)
        #expect(camera.centre.x == 6144)
        let wide = LocalMapCamera(
            bounds: (min: SIMD3(0, 0, 0), max: SIMD3(1000, 1000, 0)),
            interior: false, player: SIMD3(900, 900, 0)
        )
        #expect(wide.centre == SIMD2(500, 500))
    }

    /// Turned 90 degrees, the view's up is east: a pan up moves the centre east, and a
    /// tall bounds box is measured across the turned view.
    @Test
    func aTurnedNorthPansAlongTheTurnedView() {
        var camera = LocalMapCamera(
            bounds: (min: SIMD3(0, 0, 0), max: SIMD3(8000, 20000, 100)),
            interior: false, player: SIMD3(4000, 10000, 0), north: .pi / 2
        )
        #expect(abs(camera.turnedBoundsSize.x - 20000) < 0.01)
        #expect(abs(camera.up.x - 1) < 1e-5)
        camera.pan(by: SIMD2(0, 1000))
        #expect(abs(camera.centre.x - 4625) < 0.01, "east is clamped by the narrow side")
        camera.pan(by: SIMD2(1000, 0))
        #expect(abs(camera.centre.y - 9000) < 0.01, "right is south")
    }
}
