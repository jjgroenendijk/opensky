// How a seated player looks around in a cart: a yaw offset on top of the eye node, the look
// pitch inside the node's frame, and the forced turn and level-out of the exit. See
// docs/skyrim/camera/vehicle-camera.md.

import Foundation
import OpenSkyFormatsCore
public import simd

nonisolated public struct SeatedLook: Equatable, Sendable {
    /// The yaw offset's limit either way when `SittingAngleLimit` is 0 or less.
    public static let defaultYawLimit = Float.pi / 2
    /// How fast the offset runs back to 0, in radians a second, while looking is off.
    public static let returnRate: Float = 2
    /// How long `ZeroOutCameraPitch` takes to level the look pitch.
    public static let pitchBlendSeconds: Float = 0.75
    /// The look pitch limits relative to the eye node: 90 degrees up (short of straight
    /// up, where the view degenerates) and `fSittingMaxLookingDown` down.
    public static let maximumLookUp = MatrixMath.radians(fromDegrees: 89)

    /// Radians the view turns from the eye node's heading; positive turns left.
    public var yawOffset: Float = 0
    /// Radians the view tips from the eye node's pitch; positive looks up.
    public var lookPitch: Float = 0
    /// The cart view mode: the look pitch goes inside the cart's tilted frame.
    public var isCartView = false
    /// The look pitch when `ZeroOutCameraPitch` arrived, and the time since.
    public private(set) var pitchBlend: PitchBlend?

    public struct PitchBlend: Equatable, Sendable {
        public let start: Float
        public var elapsed: Float
    }

    public init() {}

    /// The yaw limit for `SittingAngleLimit` in radians.
    public static func yawLimit(sittingAngleLimit: Float) -> Float {
        sittingAngleLimit > 0 ? sittingAngleLimit : defaultYawLimit
    }

    /// Radians the yaw offset gains in one player update for a look input of 1.
    static let yawGain: Float = 0.1
    /// Radians a second the view turns on foot for a look input of 1.
    static let freeYawSpeed: Float = .pi

    /// The offset gained for a frame in which the free view would turn by `turn` radians.
    /// The game adds it without the frame time, so a higher frame rate turns faster.
    static func yawGain(turn: Float, dt: Float) -> Float {
        dt > 0 ? turn / (freeYawSpeed * dt) * yawGain : 0
    }

    /// One frame of look input, in radians the free view would turn. With looking off the
    /// offset runs back to 0; a pitch blend ignores pitch input.
    public mutating func advance(look: SIMD2<Float>, rules: SeatedLookRules, dt: Float) {
        let lookingEnabled = rules.lookingEnabled
        let yawLimit = Self.yawLimit(sittingAngleLimit: rules.sittingAngleLimit)
        if lookingEnabled {
            yawOffset += Self.yawGain(turn: look.x, dt: dt)
        } else {
            let step = Self.returnRate * max(dt, 0)
            yawOffset = abs(yawOffset) <= step ? 0 : yawOffset - step * (yawOffset > 0 ? 1 : -1)
        }
        yawOffset = min(max(yawOffset, -yawLimit), yawLimit)
        if var blend = pitchBlend {
            blend.elapsed += max(dt, 0)
            lookPitch = Self.blendedPitch(start: blend.start, elapsed: blend.elapsed)
            pitchBlend = blend.elapsed >= Self.pitchBlendSeconds ? nil : blend
        } else if lookingEnabled {
            lookPitch += look.y
        }
        lookPitch = min(max(lookPitch, -rules.lookDownLimit), Self.maximumLookUp)
    }

    public static let zeroPitchEvent = "ZeroOutCameraPitch"
    public static let seatEndEvent = "ExitCartEnd"

    static func isCameraEvent(_ name: String) -> Bool {
        [zeroPitchEvent, seatEndEvent].contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Acts on one graph event: `ZeroOutCameraPitch` or `ExitCartEnd`.
    public mutating func hear(_ name: String) {
        if name.caseInsensitiveCompare(Self.zeroPitchEvent) == .orderedSame {
            zeroPitch()
        } else if name.caseInsensitiveCompare(Self.seatEndEvent) == .orderedSame {
            endSeat()
        }
    }

    /// The idle starts that set and clear the cart view flag, from any actor.
    public static let cartViewStartIdle = "IdleCartPrisonerCIdle"
    public static let cartViewEndIdle = "IdleCartPrisonerCExit"

    /// The cart view flag after an actor starts the idle `editorID`.
    public static func cartView(after editorID: String, was flag: Bool) -> Bool {
        if editorID.caseInsensitiveCompare(cartViewStartIdle) == .orderedSame { return true }
        if editorID.caseInsensitiveCompare(cartViewEndIdle) == .orderedSame { return false }
        return flag
    }

    /// `ZeroOutCameraPitch`: the look pitch blends to 0.
    public mutating func zeroPitch() {
        pitchBlend = PitchBlend(start: lookPitch, elapsed: 0)
    }

    /// `ExitCartEnd`: the yaw offset is 0 at once and the pitch limits widen again. The
    /// cart view flag stays: only the exit idle's start clears it.
    public mutating func endSeat() {
        yawOffset = 0
        pitchBlend = nil
    }

    /// The smoothstep from `start` to 0. Example: 30 degrees down gives 15 at 0.375 s and
    /// 3.1 at 0.6 s.
    public static func blendedPitch(start: Float, elapsed: Float) -> Float {
        guard elapsed < pitchBlendSeconds else { return 0 }
        let share = max(elapsed, 0) / pitchBlendSeconds
        return start * (1 - (3 * share * share - 2 * share * share * share))
    }

    /// The view's rotation in the world: the eye node's rotation split into heading, pitch,
    /// and roll, with the offset added to the heading and the look pitch to the pitch, then
    /// built again. The frame faces +Y with +Z up, as an actor's root does.
    public func view(eye: simd_float3x3) -> simd_float3x3 {
        let angles = Self.angles(of: eye, cartView: isCartView)
        return Self.rotation(
            heading: angles.heading + yawOffset, pitch: angles.pitch + lookPitch,
            roll: angles.roll, cartView: isCartView
        )
    }

    /// A rotation split into its heading, pitch, and roll, in radians.
    struct Angles: Equatable {
        let heading: Float
        let pitch: Float
        let roll: Float
    }

    /// The cart view takes the tilts about the world's axes, so `rotation` does not undo it
    /// (docs/skyrim/camera/vehicle-camera.md#the-cart-view-mode).
    static func angles(of matrix: simd_float3x3, cartView: Bool) -> Angles {
        let forward = matrix * SIMD3<Float>(0, 1, 0)
        let right = matrix * SIMD3<Float>(1, 0, 0)
        if cartView {
            let up = matrix * SIMD3<Float>(0, 0, 1)
            return Angles(
                heading: -atan2f(forward.x, right.x),
                pitch: -atan2f(up.y, up.z),
                roll: -asinf(min(max(up.x, -1), 1))
            )
        }
        let heading = atan2f(-forward.x, forward.y)
        let pitch = asinf(min(max(forward.z, -1), 1))
        let local = (rotationZ(heading) * rotationX(pitch)).transpose * right
        return Angles(heading: heading, pitch: pitch, roll: atan2f(-local.z, local.x))
    }

    static func rotation(
        heading: Float,
        pitch: Float,
        roll: Float,
        cartView: Bool
    ) -> simd_float3x3 {
        cartView
            ? rotationZ(heading) * rotationY(roll) * rotationX(pitch)
            : rotationZ(heading) * rotationX(pitch) * rotationY(roll)
    }

    private static func rotationX(_ angle: Float) -> simd_float3x3 {
        let (sine, cosine) = (sinf(angle), cosf(angle))
        return simd_float3x3(columns: ([1, 0, 0], [0, cosine, sine], [0, -sine, cosine]))
    }

    private static func rotationY(_ angle: Float) -> simd_float3x3 {
        let (sine, cosine) = (sinf(angle), cosf(angle))
        return simd_float3x3(columns: ([cosine, 0, -sine], [0, 1, 0], [sine, 0, cosine]))
    }

    private static func rotationZ(_ angle: Float) -> simd_float3x3 {
        let (sine, cosine) = (sinf(angle), cosf(angle))
        return simd_float3x3(columns: ([cosine, sine, 0], [-sine, cosine, 0], [0, 0, 1]))
    }
}

/// What a cart seat lets the player do this frame, from the scripts and the settings.
nonisolated public struct SeatedLookRules: Equatable, Sendable {
    /// False while a script has the looking control off.
    public var lookingEnabled: Bool
    /// `SittingAngleLimit`, in radians; 0 or less means 90 degrees.
    public var sittingAngleLimit: Float
    /// `fSittingMaxLookingDown`, in radians.
    public var lookDownLimit: Float

    public init(lookingEnabled: Bool, sittingAngleLimit: Float, lookDownLimit: Float) {
        self.lookingEnabled = lookingEnabled
        self.sittingAngleLimit = sittingAngleLimit
        self.lookDownLimit = lookDownLimit
    }
}
