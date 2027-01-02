// The graph names of mounting, riding, and dismounting. Read from the install's
// `0_master.hkx`, the horse's `horsebehavior.hkx`, and `dragonbehavior.hkx`
// (docs/skyrim/world/riding.md).

import Foundation
import OpenSkyWorldInterface

nonisolated public enum MountGraphNames: Sendable {
    /// The rider's graph sends this when its half of the paired mount clip ends.
    public static let pairedStop = "pairedStop"
    /// The game sends this to each actor of a pair when the pair ends. The horse
    /// leaves its synchronized mount and dismount states only on it.
    public static let pairEnd = "PairEnd"
    /// The `BPND` part type of a saddle (docs/skyrim/formats/body-parts.md#bpnd).
    private static let saddlePart: UInt8 = 5

    /// The node a rider's root sits on: the saddle entry of the mount's body part data, or
    /// `SaddleBone` without one.
    public static func saddleBone(of parts: [(type: UInt8?, node: String?)]) -> String {
        parts.first { $0.type == saddlePart && $0.node != nil }?.node ?? "SaddleBone"
    }

    /// The graph sets its own `iCombatStance` on these two
    /// (docs/skyrim/animation/actor-state-graph.md#how-icombatstance-is-encoded).
    public static let combatStanceStart = ActorGraphNames.combatStanceStart
    public static let combatStanceStop = ActorGraphNames.combatStanceStop

    /// A still horse rears up on the jump key; a moving one jumps forward.
    public static let standingRearUp = "standingRearUp"
    public static let forwardJumpStart = "forwardJumpStart"

    /// The event of a horse graph, for a session with no idle records.
    static func plainEvent(
        for action: LocomotionAction, facts: LocomotionActionFacts
    ) -> String? {
        guard action == .jump else { return facts.plainEvent(for: action) }
        let velocity = facts.motion?.velocity ?? .zero
        return velocity.x == 0 && velocity.y == 0 ? standingRearUp : forwardJumpStart
    }

    /// The event a change of stance raises, or nil when it did not change.
    public static func combatStanceEvent(from old: Bool, to new: Bool) -> String? {
        guard old != new else { return nil }
        return new ? combatStanceStart : combatStanceStop
    }
}
