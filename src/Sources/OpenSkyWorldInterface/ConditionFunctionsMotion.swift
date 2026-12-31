import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import simd

/// Where one reference is and how it moves. Angles are radians, as placements store them.
nonisolated public struct ReferenceMotionFacts: Equatable, Sendable {
    public var position: SIMD3<Float>
    public var rotation: SIMD3<Float>
    /// World units per second.
    public var velocity: SIMD3<Float>
    /// The next waypoint of the path the actor follows, nil when it follows none.
    public var pathTarget: SIMD3<Float>?
    /// Set only while the actor's movement idles are checked; the pathing-target
    /// conditions answer 0 at any other time.
    public var pathingCheck: PathingCheckValues?

    public init(
        position: SIMD3<Float>,
        rotation: SIMD3<Float> = .zero,
        velocity: SIMD3<Float> = .zero,
        pathTarget: SIMD3<Float>? = nil,
        pathingCheck: PathingCheckValues? = nil
    ) {
        self.position = position
        self.rotation = rotation
        self.velocity = velocity
        self.pathTarget = pathTarget
        self.pathingCheck = pathingCheck
    }

    /// Below this a body counts as standing, in world units per second.
    static let movingThreshold: Float = 5

    package var speed: Float {
        simd_length(SIMD2(velocity.x, velocity.y))
    }

    /// Degrees from this heading to `point`, in -180...180. Heading 0 faces +Y and
    /// grows clockwise, as a placement's Z rotation does.
    package func headingAngle(to point: SIMD3<Float>) -> Float {
        let delta = point - position
        let bearing = atan2(delta.x, delta.y)
        return Self.wrappedDegrees(bearing - rotation.z)
    }

    /// This rotation about `axis` minus the other's, in degrees from 0 up to 360.
    package func relativeAngle(to other: ReferenceMotionFacts, axis: Int?) -> Float {
        guard let axis, (0 ... 2).contains(axis) else { return 0 }
        let degrees = (rotation[axis] - other.rotation[axis]) * 180 / .pi
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    /// The path's direction minus the heading, in 0...360 clockwise; Y is minus the roll.
    package func pathingAngleOffset(axis: Int) -> Float {
        guard let pathingCheck else { return 0 }
        return switch axis {
        case 1: Self.fullTurnDegrees(-rotation.y)
        case 2: Self.fullTurnDegrees(
                Self.compassRadians(pathingCheck.pathDirection) - rotation.z
            )
        default: 0
        }
    }

    /// The target velocity points straight ahead, so its angle is 0 unless it is zero.
    package var pathingTargetSpeedAngle: Float {
        guard let pathingCheck else { return 0 }
        return pathingCheck.targetSpeed > 0 ? 0 : Self.zeroVectorDegrees
    }

    /// The direction of the velocity from the actor's own facing, in 0...360 clockwise.
    package var pathingCurrentSpeedAngle: Float {
        guard pathingCheck != nil else { return 0 }
        let flat = SIMD2(velocity.x, velocity.y)
        guard simd_length(flat) > 0 else { return Self.zeroVectorDegrees }
        return Self.fullTurnDegrees(Self.compassRadians(flat) - rotation.z)
    }

    /// The direction a zero vector reports.
    static let zeroVectorDegrees: Float = 270

    /// Radians clockwise from north (+Y).
    static func compassRadians(_ direction: SIMD2<Float>) -> Float {
        atan2(direction.x, direction.y)
    }

    /// Rounded to a thousandth, wrapped into 0...360; a tiny negative angle gives 360.
    static func fullTurnDegrees(_ radians: Float) -> Float {
        let degrees = (radians * 180 / .pi * 1000).rounded() / 1000
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    /// 0 standing, 1 forward, 2 right, 3 back, 4 left.
    package var movementDirection: Float {
        guard speed >= Self.movingThreshold else { return 0 }
        let angle = Self.wrappedDegrees(atan2(velocity.x, velocity.y) - rotation.z)
        return switch angle {
        case -45 ..< 45: 1
        case 45 ..< 135: 2
        case -135 ..< -45: 4
        default: 3
        }
    }

    /// Rounded to a thousandth, so a right angle compares equal to 90.
    static func wrappedDegrees(_ radians: Float) -> Float {
        var degrees = (radians * 180 / .pi * 1000).rounded() / 1000
        degrees = degrees.truncatingRemainder(dividingBy: 360)
        if degrees > 180 {
            degrees -= 360
        }
        if degrees < -180 {
            degrees += 360
        }
        return degrees
    }
}

/// What the game fills in before it checks a list of movement idles, such as Path Start
/// (docs/skyrim/scripting/condition-functions-world.md).
nonisolated public struct PathingCheckValues: Equatable, Sendable {
    /// The path's direction where the actor stands, on the flat.
    public var pathDirection: SIMD2<Float>
    /// The walk or run speed the actor will move at, world units per second.
    public var targetSpeed: Float

    public init(pathDirection: SIMD2<Float>, targetSpeed: Float) {
        self.pathDirection = pathDirection
        self.targetSpeed = targetSpeed
    }
}
