import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldState
public import simd

/// One follower's carrier and how it sits there.
nonisolated public struct VehicleLink: Equatable, Sendable {
    public let carrier: ReferenceKey
    public var seat: VehicleSeat

    public init(
        carrier: ReferenceKey,
        seat: VehicleSeat
    ) {
        self.carrier = carrier
        self.seat = seat
    }
}

/// How a follower sits on its carrier.
nonisolated public enum VehicleSeat: Equatable, Sendable {
    /// A fixed pose in the carrier's frame.
    case fixed(float4x4)
    /// On a bone of the carrier's live pose, such as a horse's `SaddleBone`.
    case bone(String)
    /// Where the paired clip that takes the rider on or off its mount puts it.
    case clip(VehicleClipSeat)
    /// Pulled along the carrier's path, as a cart behind its horse.
    case towed(VehicleTow)
}

/// A rider that a paired clip carries on or off its mount.
nonisolated public struct VehicleClipSeat: Equatable, Sendable {
    /// Where the mount stood when the clip began. The clip does not follow a mount that moves.
    public var mountStart: float4x4?
    /// The rider's place at the last frame, which holds while the graph plays no paired clip.
    public var pose: float4x4

    public init(pose: float4x4) {
        self.pose = pose
    }
}

/// A towed follower keeps its distance to the carrier and turns toward it.
nonisolated public struct VehicleTow: Equatable, Sendable {
    /// Horizontal distance from the follower's origin to the carrier's origin.
    public let length: Float
    /// The follower's orientation at the link, and the heading of its own +Y axis then.
    /// Each frame it turns from that heading to face the carrier, so a cart placed a
    /// little off its horse's line lines up with it, as the harness pulls it in the game.
    public let orientation: float3x3
    public let linkHeading: Float
    public let linkSlope: Float
    /// Height above the carrier, used where no ground answers.
    public let rise: Float
    public var position: SIMD3<Float>
    public var heading: Float
    /// Where the wheels touch the ground, in the model frame; nil until the model loads.
    public var wheels: [SIMD2<Float>]?
    /// How each wheel of `wheels` lifts its axle as it rolls; empty for round wheels.
    public var bumps: [VehicleWheelBump] = []
    /// The cart's up axis, which lags the ground under its wheels; nil until it rests.
    public var up: SIMD3<Float>?
    /// How far the follower has rolled forward since the link, for its wheels' spin.
    public var rolled: Float = 0
    /// The heading of the body, from the rear axle to the front one. Nil follows `heading`.
    public var bodyHeading: Float?
    public var turns = VehicleWheelTurns()
    /// The cart's speed and swing, for the tow line's dynamics.
    public var motion = VehicleTowMotion()
    /// The pose the cart last came to rest in, and the hitch it rested behind. While the
    /// hitch stays there and the cart does not move, the pose holds with no ground search.
    public var rest: VehicleTowRest?
    /// How long the cart has moved slower than its rest limits behind a still hitch.
    public var quietSeconds: Float = 0

    public init(
        length: Float,
        orientation: float3x3,
        linkHeading: Float,
        linkSlope: Float,
        rise: Float,
        position: SIMD3<Float>,
        heading: Float,
        wheels: [SIMD2<Float>]? = nil,
        rolled: Float = 0,
        bodyHeading: Float? = nil,
        turns: VehicleWheelTurns = VehicleWheelTurns()
    ) {
        self.length = length
        self.orientation = orientation
        self.linkHeading = linkHeading
        self.linkSlope = linkSlope
        self.rise = rise
        self.position = position
        self.heading = heading
        self.wheels = wheels
        self.rolled = rolled
        self.bodyHeading = bodyHeading
        self.turns = turns
    }
}

/// A towed follower standing still behind a still hitch.
nonisolated public struct VehicleTowRest: Equatable, Sendable {
    public let hitch: SIMD3<Float>
    public let pose: float4x4

    public init(hitch: SIMD3<Float>, pose: float4x4) {
        self.hitch = hitch
        self.pose = pose
    }
}

/// The cart's state between frames that the tow line's dynamics need.
nonisolated public struct VehicleTowMotion: Equatable, Sendable {
    /// The cart's speed toward the hitch, in units per second.
    public var speed: Float = 0
    /// How fast the front axle turns, in radians per second.
    public var swing: Float = 0
    /// Where the hitch was last frame, for its speed.
    public var hitch: SIMD3<Float>?

    public init(speed: Float = 0, swing: Float = 0, hitch: SIMD3<Float>? = nil) {
        self.speed = speed
        self.swing = swing
        self.hitch = hitch
    }
}

/// How a wheel lifts its axle as it rolls. Its collision hull is a polygon, so the axle
/// drops a little between corners, and the hull's centre sits a little off the hinge, so
/// the axle rises and falls once a turn. See docs/skyrim/world/cart-tow-rig.md.
nonisolated public struct VehicleWheelBump: Equatable, Sendable {
    public let radius: Float
    /// The model-frame y and z of the hull's centre, from the hinge.
    public let offCentre: SIMD2<Float>
    public let facets: Int

    public init(radius: Float, offCentre: SIMD2<Float>, facets: Int = 36) {
        self.radius = radius
        self.offCentre = offCentre
        self.facets = facets
    }

    /// The hinge's height above its height on a round wheel centred on the hinge, after
    /// the wheel rolled `rolled` units forward along +Y.
    public func lift(rolled: Float) -> Float {
        guard radius > 0, facets > 2 else { return 0 }
        // Rolling forward along +Y turns the wheel the negative way about +X.
        let turn = -rolled / radius
        let centreHeight = offCentre.x * sin(turn) + offCentre.y * cos(turn)
        let facet = 2 * Float.pi / Float(facets)
        var corner = turn.truncatingRemainder(dividingBy: facet)
        if corner < 0 {
            corner += facet
        }
        return radius * (cos(corner - facet / 2) - 1) - centreHeight
    }
}
