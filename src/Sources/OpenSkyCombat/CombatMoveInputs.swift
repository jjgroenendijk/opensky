// What the movement loop reads about both fighters, and the geometry its rules share.
// See docs/skyrim/combat/movement.md#distances.

import Foundation
import OpenSkyCombatInterface
import simd

/// The facts only the movement loop reads.
nonisolated struct CombatMoveInputs: Equatable, Sendable {
    /// Where both will stand in half a second; nil works it out from the velocities.
    var actorAhead: SIMD3<Float>?
    var targetAhead: SIMD3<Float>?
    /// The heights of both bodies, scaled.
    var actorHeight: Float = 128
    var targetHeight: Float = 128
    /// A clip moves or turns the fighter.
    var clipDrives = false
    /// The advance's path is asked again soon after it failed.
    var retriesAdvance = true
    /// The combat area of the target; nil allows every point.
    var targetArea: CombatSphere?
    /// The item chosen now has a best range past `CombatMoveDistances.rangedDistance`, and the
    /// hands hold every item wanted.
    var holdsRangedItem = false
    /// The movement type has speeds to both sides.
    var movesSideways = true
    /// How long the target was out of sight, and the aim line blocked.
    var unseenSeconds: Float = 0
    var blockedSeconds: Float = 0
    /// The nearest member of its group it may run to; nil when it has none that fits.
    var ally: SIMD3<Float>?
}

nonisolated struct CombatSphere: Equatable, Sendable {
    var centre: SIMD3<Float>
    var radius: Float

    func holds(_ point: SIMD3<Float>) -> Bool {
        simd_distance(point, centre) <= radius
    }
}

nonisolated extension CombatBehaviorInputs {
    /// How far ahead the rules predict, in seconds.
    static let predictSeconds: Float = 0.5

    var actorAhead: SIMD3<Float> {
        moves.actorAhead ?? actorPosition + actorVelocity * Self.predictSeconds
    }

    var targetAhead: SIMD3<Float> {
        moves.targetAhead ?? targetPosition + targetVelocity * Self.predictSeconds
    }

    var distance3D: Float {
        simd_distance(actorPosition, targetPosition)
    }

    /// The full distance half a second ahead.
    var distanceAhead3D: Float {
        simd_distance(actorAhead, targetAhead)
    }

    /// The flat distance half a second ahead. Height counts once the centres differ by half
    /// the taller body.
    var distanceAheadInMelee: Float {
        CombatFlatDistance.between(
            actorAhead, height: moves.actorHeight, and: targetAhead, height: moves.targetHeight
        )
    }

    /// The fighter's bearing from its target, in radians.
    var bearing: Float {
        let offset = actorPosition - targetPosition
        return offset.x == 0 && offset.y == 0 ? 0 : atan2f(offset.y, offset.x)
    }

    /// The point `radius` from the target on `bearing`, at the target's height.
    func targetPoint(bearing: Float, radius: Float) -> SIMD3<Float> {
        targetPosition + SIMD3(cosf(bearing), sinf(bearing), 0) * radius
    }

    /// The point `radius` from the target on the fighter's bearing turned by `turn`, at the
    /// fighter's height.
    func ownPoint(turnedBy turn: Float = 0, radius: Float) -> SIMD3<Float> {
        var point = targetPoint(bearing: bearing + turn, radius: radius)
        point.z = actorPosition.z
        return point
    }

    /// Slower than this, in units a second, an actor stands.
    static let standingSpeed: Float = 0.0001

    /// The target moves away from the fighter, by its real velocity on the ground plane.
    var targetMovesAway: Bool {
        Self.along(targetVelocity, from: actorPosition, to: targetPosition) > Self.standingSpeed
    }

    var targetMovesCloser: Bool {
        Self.along(targetVelocity, from: actorPosition, to: targetPosition) < -Self.standingSpeed
    }

    /// The fighter moves toward its target.
    var movesCloser: Bool {
        Self.along(actorVelocity, from: actorPosition, to: targetPosition) > Self.standingSpeed
    }

    private static func along(
        _ velocity: SIMD3<Float>, from start: SIMD3<Float>, to end: SIMD3<Float>
    ) -> Float {
        let way = SIMD2(end.x - start.x, end.y - start.y)
        let length = simd_length(way)
        return length > 0 ? simd_dot(SIMD2(velocity.x, velocity.y), way / length) : 0
    }

    func facesTarget(within degrees: Float) -> Bool {
        abs(facingError) <= degrees * .pi / 180
    }

    /// How far `point`, seen from the target, lies off the way the target faces; 0 when its
    /// facing is unknown.
    func offTargetFacing(_ point: SIMD3<Float>) -> Float {
        guard let targetYaw else { return 0 }
        let offset = point - targetPosition
        guard offset.x != 0 || offset.y != 0 else { return 0 }
        return abs(CombatPlaceBook.turn(atan2f(offset.y, offset.x) - targetYaw))
    }

    /// The angle at the fighter between its path point and its target, in degrees.
    func pathAngle(to pathPoint: SIMD3<Float>) -> Float? {
        let toPoint = pathPoint - actorPosition
        let toTarget = targetPosition - actorPosition
        guard
            simd_length(SIMD2(toPoint.x, toPoint.y)) > 0,
            simd_length(SIMD2(toTarget.x, toTarget.y)) > 0 else { return nil }
        let turn = atan2f(toPoint.y, toPoint.x) - atan2f(toTarget.y, toTarget.x)
        return abs(CombatPlaceBook.turn(turn)) * 180 / .pi
    }

    /// The 20 degree rule (docs/skyrim/combat/ranged-movement.md#the-20-degree-rule).
    func mayGoOn(toward pathPoint: SIMD3<Float>) -> Bool {
        guard let angle = pathAngle(to: pathPoint) else { return true }
        return (angle > 20 && angle < 90) || angle > 160
    }
}
