// Gait speeds and angle math for the locomotion bridge, pure functions of their
// arguments. The one place OpenSky's yaw (counterclockwise from +X) becomes Havok's
// `Direction` (radians from facing, positive left).

import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated extension LocomotionBridge {
    /// Speed of one gait along `direction`, slowed by the movement type's side and back
    /// speeds (docs/skyrim/formats/movement-types.md#direction).
    func speed(of gait: LocomotionGait, along direction: SIMD2<Float>, yaw: Float) -> Float {
        speed(of: gait) * configuration.directionShare(
            of: gait,
            along: Self.local(direction, yaw: yaw)
        )
    }

    /// `direction` in the frame of `yaw`: x to the right, y forward.
    static func local(_ direction: SIMD2<Float>, yaw: Float) -> SIMD2<Float> {
        let forward = SIMD2<Float>(cosf(yaw), sinf(yaw))
        let right = SIMD2<Float>(sinf(yaw), -cosf(yaw))
        return SIMD2(simd_dot(direction, right), simd_dot(direction, forward))
    }

    /// Speed of one gait, units per second, after `SpeedMult`; worn weight slows a run, but
    /// never below the walk.
    func speed(of gait: LocomotionGait) -> Float {
        let walk = configuration.walkSpeed.value * movement.multiplier
        let base: Float = switch gait {
        case .walk: configuration.walkSpeed.value
        case .run: configuration.runSpeed.value
        case .sprint: configuration.sprintSpeed.value
        case .sneak: configuration.sneakSpeed.value
        case .swim: configuration.swimSpeed.value
        }
        let scaled = base * movement.multiplier
        return gait == .run || gait == .sprint ? movement.run(scaled, walk: walk) : scaled
    }

    /// The walk and run speed of the present movement type. The swim type gives its run only.
    public var walkRunSpeeds: (walk: Float, run: Float) {
        switch status.gait {
        case .sneak:
            let run = speed(of: .sneak)
            let walk = configuration.sneakingTypeSpeeds.map {
                $0.forwardWalk * movement.multiplier
            }
            return (walk ?? run, run)
        case .swim: return (speed(of: .swim), speed(of: .swim))
        case .walk, .run, .sprint: return (speed(of: .walk), speed(of: .run))
        }
    }

    /// The larger of the two rotate-in-place speeds of the present movement type, in radians a
    /// second. Nil without a type.
    public var rotateInPlaceSpeed: Float? {
        let own = status.gait == .sneak ? configuration.sneakingTypeSpeeds
            : configuration.walkingTypeSpeeds
        return (movement.speeds ?? own).map { max($0.rotateInPlaceWalk, $0.rotateInPlaceRun) }
    }

    /// The gait whose footstep list the player's steps use now.
    public var footstepGait: LocomotionGait {
        status.gait.footsteps(walkRunPlace: movement.walkRunPlace(
            of: Self.local(status.horizontalVelocity, yaw: status.yaw),
            defaultType: configuration.walkingTypeSpeeds
        ))
    }

    /// This frame's intent as a level world-space movement direction, unit
    /// length or shorter. The yaw basis is OpenSky's own — forward is
    /// `(cos yaw, sin yaw)` and right is a quarter turn clockwise from it — so
    /// this is where a stick or a key pair becomes a world heading.
    public func intentDirection(yaw: Float) -> SIMD2<Float> {
        let forward = SIMD2<Float>(cosf(yaw), sinf(yaw))
        let right = SIMD2<Float>(sinf(yaw), -cosf(yaw))
        var direction = forward * intent.moveForward + right * intent.moveRight
        let magnitude = simd_length(direction)
        if magnitude > 1 {
            direction /= magnitude
        }
        return direction
    }

    /// Movement direction as the graph wants it: the fraction of a turn clockwise from
    /// facing, in [0, 1), so 0.25 is right. Zero when standing still. Source: the
    /// places of `MT_Direction_Blend` (docs/skyrim/animation/locomotion-graph.md).
    static func graphDirection(of direction: SIMD2<Float>, yaw: Float) -> Float {
        guard direction != SIMD2<Float>() else { return 0 }
        let left = shortestAngle(from: yaw, to: atan2f(direction.y, direction.x))
        let turn = -left / (2 * .pi)
        return turn < 0 ? turn + 1 : turn
    }

    /// `TurnDelta` for a counter-clockwise turn of `radians` over `seconds`: degrees per
    /// second, positive left (docs/skyrim/animation/locomotion-graph.md).
    public static func turnRate(radians: Float, seconds: Float) -> Float {
        seconds > 0 ? radians / seconds * 180 / .pi : 0
    }

    /// Signed angle from one heading to another, in (-pi, pi].
    static func shortestAngle(from start: Float, to end: Float) -> Float {
        var delta = (end - start).truncatingRemainder(dividingBy: 2 * .pi)
        if delta > .pi {
            delta -= 2 * .pi
        } else if delta <= -.pi {
            delta += 2 * .pi
        }
        return delta
    }
}
