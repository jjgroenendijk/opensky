// The soft auto-aim of the player's projectiles: one target picked inside a
// small screen window, and a launch direction turned a little toward it.
// docs/skyrim/combat/assist.md#projectile-auto-aim.

import Foundation
public import OpenSkyFormatsESM
import simd

/// One actor the auto-aim may pick, with the box it covers on the screen.
nonisolated public struct ProjectileAimCandidate: Equatable, Sendable {
    public let key: ReferenceKey
    /// The centre of the actor's bounding sphere, which the shot turns toward.
    public let centre: SIMD3<Float>
    /// The maximum X of the actor's bounds, without its scale.
    public let halfWidth: Float
    /// The radius of the bounding sphere: half the height of the box.
    public let radius: Float

    public init(key: ReferenceKey, centre: SIMD3<Float>, halfWidth: Float, radius: Float) {
        self.key = key
        self.centre = centre
        self.halfWidth = halfWidth
        self.radius = radius
    }
}

/// The view the player aims through: its vertical field of view, and its width over
/// its height.
nonisolated public struct ProjectileAimView: Equatable, Sendable {
    public var fovYRadians: Float
    public var aspect: Float

    public init(fovYRadians: Float, aspect: Float = 1) {
        self.fovYRadians = fovYRadians
        self.aspect = aspect
    }
}

nonisolated public enum ProjectileAutoAim {
    /// A candidate farther away is not picked.
    public static let range: Float = 1800
    /// How far the window reaches from the crosshair, where the screen edge is 1.
    public static let window: Float = 0.03
    /// The first candidate must beat this offset in one direction.
    static let firstOffset = SIMD2<Float>(0.5, 0.5)
    /// The view cone of the player's character: less than this to each side of its heading.
    public static let coneHalfAngle: Float = 95 * .pi / 180
    /// The points of a candidate a sight line ends at, as shares of its eye height.
    public static let sightShares: [Float] = [0.5, 0.85, 0.15]
    /// The largest turn in degrees, by case.
    public static let thirdPersonTurn: Float = 2
    public static let firstPersonTurn: Float = 1

    /// The box of `candidate` on the screen, where the centre is 0 and each edge is 1. Nil
    /// for an actor behind the camera, and for one that fills the screen on one axis.
    public static func screenBox(
        of candidate: ProjectileAimCandidate, from origin: SIMD3<Float>, forward: SIMD3<Float>,
        view: ProjectileAimView
    ) -> (low: SIMD2<Float>, high: SIMD2<Float>)? {
        let offset = candidate.centre - origin
        guard simd_length(forward) > 0 else { return nil }
        let forward = simd_normalize(forward)
        let depth = simd_dot(offset, forward)
        let tangent = tan(view.fovYRadians / 2)
        guard depth > 0, tangent > 0, view.aspect > 0 else { return nil }
        var right = simd_cross(forward, SIMD3<Float>(0, 0, 1))
        right = simd_length(right) < 1e-4 ? SIMD3(1, 0, 0) : simd_normalize(right)
        let up = simd_cross(right, forward)
        let scale = SIMD2(1 / (depth * tangent * view.aspect), 1 / (depth * tangent))
        let middle = SIMD2(simd_dot(offset, right), simd_dot(offset, up)) * scale
        let half = SIMD2(candidate.halfWidth, candidate.radius) * scale
        let low = simd_clamp(middle - half, SIMD2(-1, -1), SIMD2(1, 1))
        let high = simd_clamp(middle + half, SIMD2(-1, -1), SIMD2(1, 1))
        let fills = (low.x <= -1 && high.x >= 1) || (low.y <= -1 && high.y >= 1)
        return fills ? nil : (low, high)
    }

    /// Walks the candidates in their order. One whose box overlaps the window takes the
    /// place of the best one when its middle is nearer sideways, or nearer up and down.
    public static func pick(
        _ candidates: [ProjectileAimCandidate], from origin: SIMD3<Float>,
        forward: SIMD3<Float>, view: ProjectileAimView
    ) -> ProjectileAimCandidate? {
        var best: ProjectileAimCandidate?
        var bestOffset = firstOffset
        for candidate in candidates where simd_distance(candidate.centre, origin) <= range {
            guard
                let box = screenBox(of: candidate, from: origin, forward: forward, view: view),
                box.low.x <= window, box.high.x >= -window,
                box.low.y <= window, box.high.y >= -window
            else { continue }
            let offset = simd_abs((box.low + box.high) / 2)
            if offset.x < bestOffset.x || offset.y < bestOffset.y {
                best = candidate
                bestOffset = offset
            }
        }
        return best
    }

    /// Whether `point` lies in the view cone of a character at `eyes` with this yaw. The
    /// angle is flat, so height does not count.
    public static func isInCone(_ point: SIMD3<Float>, eyes: SIMD3<Float>, yaw: Float) -> Bool {
        let away = SIMD2(point.x - eyes.x, point.y - eyes.y)
        guard simd_length(away) > 0 else { return true }
        let angle = remainder(atan2(away.y, away.x) - yaw, 2 * .pi)
        return abs(angle) < coneHalfAngle
    }

    /// 1 degree in first person and 2 in third person, on each axis.
    public static func largestTurn(firstPerson: Bool) -> Float {
        firstPerson ? firstPersonTurn : thirdPersonTurn
    }

    /// `direction` turned toward `target` by at most `degrees` sideways, and at most
    /// `degrees` up or down.
    public static func turned(
        _ direction: SIMD3<Float>, toward target: SIMD3<Float>, atMost degrees: Float
    ) -> SIMD3<Float> {
        guard simd_length(direction) > 0, simd_length(target) > 0 else { return direction }
        let from = angles(of: direction)
        let goal = angles(of: target)
        let limit = degrees * .pi / 180
        let yaw = from.x + min(limit, max(-limit, remainder(goal.x - from.x, 2 * .pi)))
        let pitch = from.y + min(limit, max(-limit, goal.y - from.y))
        return SIMD3(cos(yaw) * cos(pitch), sin(yaw) * cos(pitch), sin(pitch))
    }

    /// The yaw and the pitch of `direction`.
    private static func angles(of direction: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2(
            atan2(direction.y, direction.x),
            atan2(direction.z, simd_length(SIMD2(direction.x, direction.y)))
        )
    }
}
