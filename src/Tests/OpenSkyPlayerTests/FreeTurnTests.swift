// The camera's turn around a player that stands still
// (docs/skyrim/camera/player-camera.md#the-free-turn).

import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct FreeTurnTests {
    private static let rest = FreeTurn.Conditions(isAtRest: true, isKeyHeld: false)
    private static let key = FreeTurn.Conditions(isAtRest: false, isKeyHeld: true)
    private static let both = FreeTurn.Conditions(isAtRest: true, isKeyHeld: true)
    private static let none = FreeTurn.Conditions(isAtRest: false, isKeyHeld: false)

    private func camera(yaw: Float = 1, pitch: Float = 0.1) -> FreeFlyCamera {
        FreeFlyCamera(position: .zero, yaw: yaw, pitch: pitch)
    }

    @Test func aPlayerAtRestKeepsTheHeading() {
        var turn = FreeTurn()
        var own = camera()
        let takesLook = turn.advance(Self.rest, look: [2, 1], dt: 0.1, own: &own)
        #expect(takesLook)
        #expect(own.yaw == 1 && own.pitch == 0.1)
        #expect(abs(turn.yaw + 0.6) < 1e-5, "right is clockwise")
        #expect(abs(turn.pitch - 0.3) < 1e-5)
        let shown = turn.turned(own)
        #expect(abs(shown.yaw - 0.4) < 1e-5 && abs(shown.pitch - 0.4) < 1e-5)
    }

    /// The picture does not jump when the character takes the turn.
    @Test func theCharacterTakesTheTurnAtOnce() {
        var turn = FreeTurn(yaw: -0.5, pitch: 0.2)
        var own = camera()
        let shown = turn.turned(own)
        let takesLook = turn.advance(Self.none, look: [2, 1], dt: 0.1, own: &own)
        #expect(!takesLook)
        #expect(own.yaw == shown.yaw && own.pitch == shown.pitch)
        #expect(turn.isZero)
    }

    @Test func thePitchStaysShortOfStraightUp() {
        var turn = FreeTurn()
        var own = camera()
        _ = turn.advance(Self.rest, look: [0, 100], dt: 0.1, own: &own)
        #expect(abs(own.pitch + turn.pitch - FreeFlyCamera.maxPitch) < 1e-5)
    }

    /// With the weapon out only the held key turns the camera, and the release drops the turn.
    @Test func theHeldKeyAloneTurnsNobody() {
        var turn = FreeTurn()
        var own = camera()
        _ = turn.advance(Self.key, look: [1, 1], dt: 0.1, own: &own)
        #expect(abs(turn.yaw + 0.3) < 1e-5)
        #expect(turn.pitch == 0, "up and down zooms")
        _ = turn.advance(Self.none, look: .zero, dt: 0.1, own: &own)
        #expect(turn.isZero)
        #expect(own.yaw == 1)
    }

    @Test func theReleaseKeepsTheTurnAtRest() {
        var turn = FreeTurn()
        var own = camera()
        _ = turn.advance(Self.both, look: [1, 0], dt: 0.1, own: &own)
        _ = turn.advance(Self.rest, look: .zero, dt: 0.1, own: &own)
        #expect(abs(turn.yaw + 0.3) < 1e-5)
        _ = turn.advance(Self.key, look: .zero, dt: 0.1, own: &own)
        #expect(abs(own.yaw - 0.7) < 1e-5, "a drawn weapon ends the turn at rest")
        #expect(turn.isZero)
    }

    /// A normal turn is pi times the look and the frame time, a normal pitch 0.1 times the look.
    @Test func theLookInputOfAPointerMove() {
        let input = CameraInput(lookRight: 40, lookUp: 20, dt: 0.02)
        var own = camera(yaw: 0, pitch: 0)
        own.applyLook(lookRight: 40, lookUp: 20)
        #expect(abs(input.gameLook.x * .pi * 0.02 + own.yaw) < 1e-5)
        #expect(abs(input.gameLook.y * 0.1 - own.pitch) < 1e-5)
        #expect(CameraInput(lookRight: 40, dt: 0).gameLook == .zero)
    }
}
