// The world map camera: its place, its zoom over the land, and its soft turn limits.

import OpenSkyMenusInterface
import simd
import Testing

struct WorldMapCameraTests {
    private static let limits = WorldMapLimits(
        minimum: SIMD2(-100_000, -100_000), maximum: SIMD2(100_000, 100_000),
        minHeight: 100, maxHeight: 400, initialPitch: 45
    )

    private static func camera(at focus: SIMD2<Float> = .zero) -> WorldMapCamera {
        WorldMapCamera(limits: limits, focus: focus)
    }

    @Test func theCameraOpensWithItsFocusInTheMiddle() {
        var camera = Self.camera(at: SIMD2(900_000, 0))
        #expect(camera.focus == SIMD2(100_000, 0), "the start focus is clamped")
        #expect(camera.height == 175, "a quarter of the way up at the opening")
        #expect(simd_distance(camera.centre, camera.focus) < 0.1)
        let eye = camera.eye
        camera.zoom(by: -0.75)
        #expect(camera.height == 400)
        #expect(SIMD2(camera.eye.x, camera.eye.y) == SIMD2(eye.x, eye.y), "straight up")
        #expect(camera.centre.y > 100, "so the screen centre drifts")
        camera.zoom(by: 1000)
        #expect(camera.height == 100)
    }

    @Test func theCameraKeepsItsHeightOverAHill() {
        var camera = Self.camera()
        let start = camera.height
        camera.follow(land: 0, frameTime: 0.025)
        camera.follow(land: 30, frameTime: 0.025)
        #expect(abs(camera.ground - 3) < 1e-4, "4 times the frame time of the way")
        #expect(abs(camera.height - start) < 1e-3)
        #expect(camera.zoomLevel < 0.25)
        camera.follow(land: 3, frameTime: 1)
        #expect(abs(camera.ground - 3) < 1e-4)
        let slow = camera
        camera.follow(land: 1000, frameTime: 1)
        var capped = slow
        capped.follow(land: 1000, frameTime: WorldMapCamera.longestFrame)
        #expect(camera == capped, "a long frame counts as 0.033 s")
        #expect(camera.zoomLevel == 0, "the level stops at 0, and the camera rises")
        #expect(camera.height > start)
    }

    /// The first reading counts as it is, so the map opens above a mountain, not inside it.
    @Test func theFirstLandHeightIsNotSmoothed() {
        var camera = Self.camera()
        let start = camera.height
        let level = camera.zoomLevel
        #expect(camera.ground == 0)
        camera.follow(land: 5000, frameTime: 0.025)
        #expect(camera.ground == 5000)
        #expect(camera.zoomLevel == level)
        #expect(abs(camera.height - start - 5000) < 0.01)
    }

    @Test func fallingLandLiftsTheLevelPastOneAndZoomDoesNot() {
        var camera = Self.camera()
        camera.zoom(by: -10)
        #expect(camera.zoomLevel == 1)
        camera.follow(land: 0, frameTime: 0.025)
        camera.follow(land: -300, frameTime: 0.025)
        #expect(camera.zoomLevel > 1)
        let raised = camera.zoomLevel
        camera.zoom(by: -1)
        #expect(camera.zoomLevel == raised)
    }

    @Test func aStepOutwardShrinksAndAStepBackDoesNot() {
        var camera = Self.camera()
        camera.turn(yaw: 20, pitch: 15)
        #expect(camera.yaw == 20)
        #expect(camera.pitch == 60)
        camera.turn(yaw: 10, pitch: 10)
        #expect(camera.yaw == 25, "half of 40 degrees out, half of the step")
        #expect(camera.pitch == 65)
        camera.turn(yaw: -5, pitch: -20)
        #expect(camera.yaw == 20)
        #expect(camera.pitch == 45)
        camera.turn(yaw: 0, pitch: 90)
        #expect(camera.pitch == 90, "a hard limit straight down")
    }

    @Test func aScreenPointFindsItsPlaceOnTheMap() throws {
        var camera = Self.camera()
        let lens = MapLens(fieldOfView: .pi / 2, aspectRatio: 2)
        let middle = try #require(camera.place(under: .zero, lens: lens))
        #expect(simd_distance(middle, camera.centre) < 0.01)
        let low = try #require(camera.place(under: SIMD2(0, -1), lens: lens))
        #expect(abs(low.y - camera.eye.y) < 0.01, "45 degrees under the middle is straight down")
        #expect(camera.place(under: SIMD2(0, 1), lens: lens) == nil, "the horizon")
        let side = try #require(camera.place(under: SIMD2(0.5, 0), lens: lens))
        #expect(side.x > 0 && abs(side.y - middle.y) < 0.01)
        camera.turn(yaw: 40, pitch: 0)
        let turned = try #require(camera.place(under: .zero, lens: lens))
        #expect(simd_distance(turned, camera.centre) < 0.01)
    }

    @Test func thePanFollowsTheYawAndTheZoom() {
        var camera = Self.camera()
        camera.pan(by: SIMD2(0, 0.5))
        #expect(camera.focus == SIMD2(0, 0.5 * 63750))
        camera = Self.camera()
        camera.turn(yaw: 30, pitch: 0)
        camera.pan(by: SIMD2(0, 3))
        #expect(abs(simd_length(camera.focus) - 63750) < 1, "a frame's input is cut to 1")
        #expect(abs(camera.focus.x - 31875) < 1, "up on the screen is 30 degrees right")
        camera.pan(by: SIMD2(1, 0))
        #expect(camera.focus.y < 55210, "right on the screen turns to the south")
    }
}
