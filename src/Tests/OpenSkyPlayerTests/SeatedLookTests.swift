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

    /// A level eye along a road that goes down by `slope` toward `heading`, clockwise from +Y.
    private static func eye(downBy slope: Float, toward heading: Float) -> simd_float3x3 {
        SeatedLook.rotation(heading: -heading, pitch: -slope, roll: 0, cartView: false)
    }

    @Test(arguments: [
        (heading: Float(0), forwardDown: Float(19), rightUp: Float(0)),
        (90, 0, 19), (180, -19, 0), (306, 11.03, -15.27)
    ])
    func theCartViewTurnsWithTheHeadingOfTheSlope(
        heading: Float, forwardDown: Float, rightUp: Float
    ) {
        var look = SeatedLook()
        look.isCartView = true
        let view = look.view(
            eye: Self.eye(downBy: 19 * Self.degree, toward: heading * Self.degree)
        )
        #expect(abs(asinf(-view.columns.1.z) / Self.degree - forwardDown) < 0.02)
        #expect(abs(asinf(view.columns.0.z) / Self.degree - rightUp) < 0.02)
    }

    @Test
    func aLevelEyeGivesTheSameViewInBothModes() {
        var look = SeatedLook()
        look.yawOffset = 0.3
        look.lookPitch = 0.2
        let eye = Self.eye(downBy: 0, toward: 1.2)
        let normal = look.view(eye: eye)
        look.isCartView = true
        #expect(simd_almost_equal_elements(look.view(eye: eye), normal, 1e-5))
    }

    @Test
    func theNormalViewStaysOnTheEye() {
        let eye = SeatedLook.rotation(heading: 0.4, pitch: -0.2, roll: 0.1, cartView: false)
        #expect(simd_almost_equal_elements(SeatedLook().view(eye: eye), eye, 1e-5))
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
