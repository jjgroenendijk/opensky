// The world map's inputs over one frame: zoom, the turn, and the pan at the screen edge.

@testable import OpenSkyMenus
@testable import OpenSkyMenusInterface
import simd
import Testing

struct WorldMapInputTests {
    private static let view = SIMD2<Float>(1602, 902)
    private static let frame: Float = 1 / 60

    private static func camera() -> WorldMapCamera {
        WorldMapCamera(limits: WorldMapLimits(
            minimum: SIMD2(-900_000, -900_000), maximum: SIMD2(900_000, 900_000),
            minHeight: 50000, maxHeight: 80000, initialPitch: 50
        ), focus: .zero)
    }

    /// The camera after one frame of `input`.
    private static func moved(
        _ input: WorldMapInput, frameTime: Float = frame, look: MapLook = MapLook()
    ) -> WorldMapCamera {
        var (camera, input) = (camera(), input)
        input.apply(to: &camera, frameTime: frameTime, look: look)
        return camera
    }

    @Test func aWheelEventAndATriggerZoomByTheFrameTime() {
        var wheel = WorldMapInput()
        wheel.zoom(by: 1, gamepad: false)
        #expect(abs(Self.moved(wheel).zoomLevel - (0.25 - 4 * Self.frame)) < 1e-5)
        var trigger = WorldMapInput()
        trigger.zoom(by: 0.5, gamepad: true)
        #expect(abs(Self.moved(trigger, frameTime: 0.1).zoomLevel - 0.15) < 1e-5)
        var camera = Self.camera()
        wheel.apply(to: &camera, frameTime: Self.frame, look: MapLook())
        let once = camera
        wheel.apply(to: &camera, frameTime: Self.frame, look: MapLook())
        #expect(camera == once, "an event counts in one frame")
    }

    @Test func theMouseTurnsOnlyWhileTheButtonIsHeld() {
        var input = WorldMapInput()
        input.moveMouse(by: SIMD2(10, 10))
        #expect(Self.moved(input) == Self.camera())
        input.holdTurn(true)
        input.moveMouse(by: SIMD2(100, 100))
        let turned = Self.moved(input)
        #expect(abs(turned.yaw - 4.3) < 1e-4)
        #expect(abs(turned.pitch - 50 - 3.05) < 1e-3, "a count down looks down")
        let inverted = Self.moved(input, look: MapLook(mouseScale: 2, invertsY: true))
        #expect(abs(inverted.yaw - 8.6) < 1e-4)
        #expect(abs(inverted.pitch - 50 + 6.1) < 1e-3)
        input.pause()
        #expect(Self.moved(input) == Self.camera())
    }

    @Test func theStickPitchTakesTheFrameTimeTwice() {
        var input = WorldMapInput()
        input.stick = SIMD2(1, -1)
        let fast = Self.moved(input)
        #expect(abs(fast.yaw - 58 * Self.frame) < 1e-4)
        #expect(abs(fast.pitch - 50 - 16 * Self.frame) < 1e-3, "stick down looks down")
        let slow = Self.moved(input, frameTime: 1, look: MapLook(stickScale: 0.5))
        #expect(abs(slow.yaw - 29 * WorldMapCamera.longestFrame) < 1e-4)
        #expect(abs(slow.pitch - 50 - 24 * WorldMapCamera.longestFrame) < 1e-3)
    }

    @Test func theCursorPansFromTheEdgeZoneOn() {
        func focus(x: Float, y: Float) -> SIMD2<Float> {
            var input = WorldMapInput()
            input.moveCursor(to: SIMD2(x, y), in: Self.view)
            return Self.moved(input).focus
        }
        let full = 63750 * Self.frame
        #expect(focus(x: 801, y: 451) == .zero)
        #expect(focus(x: 1500, y: 451) == .zero, "inside 90 % of the way")
        #expect(abs(focus(x: 1602, y: 451).x - full) < 0.1)
        #expect(abs(focus(x: 1582, y: 451).x - full) < 25, "the safe zone starts at 1582.25")
        #expect(abs(focus(x: 1543.1875, y: 451).x - full / 2) < 1)
        #expect(abs(focus(x: 801, y: 0).y - full) < 0.1, "up at the top edge")
        #expect(focus(x: 801, y: 25) == .zero, "only at the edge itself")
        // In a corner the way there is measured in points, so a wide view pans more sideways.
        let corner = focus(x: 1602, y: 0)
        let aspect = Self.view.x / Self.view.y
        let area = 1 - SIMD2(1, aspect) * 15 / 640
        #expect(abs(corner.x / corner.y - aspect * area.x / area.y) < 0.01)
        #expect(abs((corner * corner).sum().squareRoot() - full) < 0.1)
        var turning = WorldMapInput()
        turning.holdTurn(true)
        turning.moveCursor(to: SIMD2(1602, 451), in: Self.view)
        #expect(turning.cursor == .zero, "the cursor stays in the middle")
        turning.moveCursor(to: .zero, in: .zero)
        #expect(turning.isTurning)
    }

    /// A full stick crosses half of the screen in 0.96 seconds, and stops at the safe zone.
    @Test func theLeftStickMovesTheCursor() {
        var input = WorldMapInput()
        var camera = Self.camera()
        input.pushCursor(SIMD2(0.5, 1), aspectRatio: 2)
        input.apply(to: &camera, frameTime: 0.1, look: MapLook())
        #expect(abs(input.cursor.x - 0.05209) < 1e-4)
        #expect(abs(input.cursor.y - 0.20834) < 1e-4, "as fast up the screen as across it")
        input.apply(to: &camera, frameTime: 10, look: MapLook())
        #expect(simd_distance(input.cursor, SIMD2(1 - 15.0 / 640, 1 - 30.0 / 640)) < 1e-5)
        input.pause()
        input.apply(to: &camera, frameTime: 1, look: MapLook())
        #expect(input.cursor == .zero)
    }

    /// At the edge the stick's own direction and amount pan, and only outward.
    @Test func theStickPansWhileItPushesOutward() {
        var input = WorldMapInput()
        var camera = Self.camera()
        input.pushCursor(SIMD2(1, 0), aspectRatio: 1.6)
        input.apply(to: &camera, frameTime: 1, look: MapLook())
        func moved(_ stick: SIMD2<Float>) -> SIMD2<Float> {
            var (view, next) = (camera, input)
            next.pushCursor(stick, aspectRatio: 1.6)
            next.apply(to: &view, frameTime: 0.001, look: MapLook())
            return view.focus - camera.focus
        }
        #expect(abs(moved(SIMD2(0.5, 0)).x - 0.0005 * 63750) < 0.1)
        #expect(moved(SIMD2(0, 1)) == .zero, "not at the top edge")
        #expect(moved(SIMD2(-1, 0)) == .zero)
        #expect(moved(.zero) == .zero, "a stick at rest does not pan")
        input.moveCursor(to: SIMD2(1602, 451), in: Self.view)
        #expect(Self.moved(input).focus.x > 0, "the mouse pans at the edge at rest")
    }

    @Test func aHeldKeyPansTheSameEachFrame() {
        var input = WorldMapInput()
        input.heldDirections = [.up]
        #expect(Self.moved(input).focus == Self.moved(input, frameTime: 0.1).focus)
        #expect(abs(Self.moved(input).focus.y - 0.02 * 63750) < 0.1)
        input.heldDirections = [.left, .down]
        let both = Self.moved(input).focus
        #expect(both.x < 0 && both.y < 0)
        input.heldDirections = [.left, .right]
        #expect(Self.moved(input).focus == .zero)
    }

    @Test func aTriggerCountsHowFarItIsPulled() {
        #expect(GamepadSnapshot(triggers: SIMD2(0, 0.05)).mapZoom == 0)
        #expect(abs(GamepadSnapshot(triggers: SIMD2(0, 0.525)).mapZoom - 0.5) < 1e-5)
        #expect(GamepadSnapshot(triggers: SIMD2(1, 0)).mapZoom == -1)
        var pressed = GamepadSnapshot(triggers: SIMD2(0.2, 0))
            .merged(with: GamepadSnapshot(triggers: SIMD2(0.1, 0.3)))
        #expect(pressed.triggers == SIMD2(0.2, 0.3))
        pressed.press([.leftTrigger, .rightTrigger])
        #expect(pressed.triggers == SIMD2(1, 1))
        #expect(pressed.pressed == [.leftTrigger, .rightTrigger])
    }
}
