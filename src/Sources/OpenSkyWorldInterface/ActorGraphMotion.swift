import Foundation
import OpenSkyBehavior
import simd

/// What an actor's movement drive does, as the graph's locomotion inputs see it.
nonisolated public struct ActorGraphMotion: Equatable, Sendable {
    public var isMoving: Bool
    public var isSprinting: Bool
    public var isSneaking: Bool
    /// The mount's rider has a weapon out. A change raises the horse graphs' stance events.
    public var isInCombatStance: Bool

    /// The way the actor moves, as the share of a turn clockwise from its facing, 0 up to 1:
    /// 0 is ahead, 0.25 to the right (docs/skyrim/animation/locomotion-graph.md).
    public var direction: Float = 0

    public static let still = ActorGraphMotion()
    /// Slower than this, in units per second, a driven actor counts as standing.
    public static let movingSpeed: Float = 0.5

    public init(
        isMoving: Bool = false,
        isSprinting: Bool = false, isSneaking: Bool = false, isInCombatStance: Bool = false
    ) {
        self.isMoving = isMoving
        self.isSprinting = isSprinting
        self.isSneaking = isSneaking
        self.isInCombatStance = isInCombatStance
    }

    /// The `direction` of a move, x to the right and y forward.
    public static func direction(along local: SIMD2<Float>) -> Float {
        guard local != .zero else { return 0 }
        let turn = atan2f(local.x, local.y) / (2 * .pi)
        return turn < 0 ? turn + 1 : turn
    }
}
