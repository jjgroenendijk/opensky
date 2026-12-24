// The seated look in a cart: the yaw clamp and return, the pitch blend of the exit, and the
// axis order of the cart view mode. No game assets.

@testable import OpenSkyPlayer
import simd
import Testing

struct SeatedLookTests {
    private static let degree = Float.pi / 180
    private static let dt: Float = 1 / 60

    /// Rules with a look-down limit of 40 degrees.
    private static func rules(_ lookingEnabled: Bool, yawLimit: Float) -> SeatedLookRules {
        SeatedLookRules(
            lookingEnabled: lookingEnabled, sittingAngleLimit: yawLimit,
            lookDownLimit: 40 * degree
        )
    }

    @Test
    func theYawOffsetHoldsWhereLeftAndStopsAtTheLimit() {
        var look = SeatedLook()
        let limit = SeatedLook.yawLimit(sittingAngleLimit: 2.618)
        // A look input of 1 turns the view on foot by 180 degrees a second.
        let turn = SIMD2(Float.pi * Self.dt, 0)
        look.advance(look: turn, rules: Self.rules(true, yawLimit: limit), dt: Self.dt)
        #expect(abs(look.yawOffset - 0.1) < 1e-5)
        for _ in 0 ..< 30 {
            look.advance(look: turn, rules: Self.rules(true, yawLimit: limit), dt: Self.dt)
        }
        #expect(abs(look.yawOffset - 2.618) < 1e-5)
        #expect(SeatedLook.yawLimit(sittingAngleLimit: 0) == .pi / 2)
    }

    /// One mouse count is the same turn on foot at any frame rate, and twice the seated turn
    /// at twice the frame rate.
    @Test
    func theSeatedGainHasNoFrameTime() {
        let count: Float = 0.045 * Self.degree
        let slow = SeatedLook.yawGain(turn: count, dt: 1 / 30)
        #expect(abs(slow - 0.043 * Self.degree) < 1e-5)
        #expect(abs(SeatedLook.yawGain(turn: count, dt: 1 / 60) - 2 * slow) < 1e-6)
        #expect(SeatedLook.yawGain(turn: count, dt: 0) == 0)
    }

    @Test
    func withLookingOffTheOffsetRunsBackAt2RadiansASecond() {
        var look = SeatedLook()
        look.yawOffset = 2.618
        var seconds: Float = 0
        while look.yawOffset > 0 {
            look.advance(
                look: [1, 1], rules: Self.rules(false, yawLimit: 2.618), dt: Self.dt
            )
            seconds += Self.dt
        }
        // 2.618 / 2 = 1.31 s, and input does nothing meanwhile.
        #expect(abs(seconds - 1.31) < 0.02)
        #expect(look.lookPitch == 0)
    }

    @Test
    func theLookPitchStopsAt40DegreesDown() {
        var look = SeatedLook()
        look.advance(
            look: [0, -2], rules: Self.rules(true, yawLimit: 1), dt: Self.dt
        )
        #expect(abs(look.lookPitch + 40 * Self.degree) < 1e-5)
    }

    @Test
    func zeroOutCameraPitchBlendsBySmoothstepAndIgnoresInput() {
        let start = -30 * Self.degree
        #expect(abs(SeatedLook.blendedPitch(start: start, elapsed: 0.375) + 15 * Self.degree) <
            1e-4)
        #expect(abs(SeatedLook.blendedPitch(start: start, elapsed: 0.6) + 3.12 * Self.degree) <
            1e-3)
        #expect(SeatedLook.blendedPitch(start: start, elapsed: 0.75) == 0)
        var look = SeatedLook()
        look.lookPitch = start
        look.zeroPitch()
        for _ in 0 ..< 60 where look.pitchBlend != nil {
            look.advance(
                look: [0, -1], rules: Self.rules(true, yawLimit: 1), dt: Self.dt
            )
        }
        #expect(look.lookPitch == 0)
        #expect(look.pitchBlend == nil)
    }

    @Test
    func theCartViewPutsTheLookPitchInsideTheTiltedFrame() {
        // A cart rolled 10 degrees; the player looks 30 degrees up.
        let roll = 10 * Self.degree
        let eye = SeatedLook.rotation(heading: 0, pitch: 0, roll: roll, cartView: false)
        var look = SeatedLook()
        look.lookPitch = 30 * Self.degree
        let normal = look.view(eye: eye)
        look.isCartView = true
        let cart = look.view(eye: eye)
        let forward = SIMD3<Float>(0, 1, 0)
        // The normal view pitches about the level side axis: forward stays in the Y-Z plane.
        #expect(abs((normal * forward).x) < 1e-5)
        // The cart view pitches about the rolled side axis, so forward leans sideways.
        #expect(abs((cart * forward).x - sinf(roll) * sinf(30 * Self.degree)) < 1e-4)
        // Both keep the roll and the pitch amount.
        #expect(abs((normal * forward).z - sinf(30 * Self.degree)) < 1e-4)
    }

    @Test
    func theAnglesRoundTrip() {
        for cartView in [false, true] {
            let matrix = SeatedLook.rotation(
                heading: 0.4,
                pitch: -0.2,
                roll: 0.1,
                cartView: cartView
            )
            let angles = SeatedLook.angles(of: matrix, cartView: cartView)
            #expect(abs(angles.heading - 0.4) < 1e-5)
            #expect(abs(angles.pitch + 0.2) < 1e-5)
            #expect(abs(angles.roll - 0.1) < 1e-5)
        }
    }

    /// `ZeroOutCameraPitch` starts the blend; `ExitCartEnd` zeroes the yaw and drops the
    /// blend. Other events and other cases of a name change nothing.
    @Test
    func theGraphEventsZeroThePitchAndEndTheSeat() {
        var look = SeatedLook()
        look.yawOffset = 1
        look.lookPitch = -0.3
        look.hear("zerooutcamerapitch")
        #expect(look.pitchBlend?.start == -0.3)
        look.hear("SomethingElse")
        #expect(look.yawOffset == 1)
        look.isCartView = true
        look.hear("ExitCartEnd")
        #expect(look.yawOffset == 0)
        #expect(look.pitchBlend == nil)
        #expect(look.isCartView, "only the exit idle clears the cart view")
        #expect(SeatedLook.isCameraEvent("EXITCARTEND"))
        #expect(!SeatedLook.isCameraEvent("FootLeft"))
    }

    @Test
    func theCartIdlesSetAndClearTheCartView() {
        #expect(SeatedLook.cartView(after: "idlecartprisonercidle", was: false))
        #expect(!SeatedLook.cartView(after: "IdleCartPrisonerCExit", was: true))
        #expect(SeatedLook.cartView(after: "IdleStop", was: true))
        #expect(!SeatedLook.cartView(after: "IdleStop", was: false))
    }
}
