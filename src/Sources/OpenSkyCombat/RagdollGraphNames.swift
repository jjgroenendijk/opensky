// The graph event names death and ragdoll bind to, read from the behavior
// census over the install, never from memory. Raised: `bleedOutStart`, `bleedOutStop`,
// and `DeathAnim`. Observed: `AddRagdollToWorld`, `NPCAddRagdollToWorld`,
// `Ragdoll`, and `RagdollInstant`, the hand-off to physics.
// See docs/skyrim/physics/ragdoll.md.

import Foundation

nonisolated public enum RagdollGraphNames: Sendable {
    // MARK: - Events raised into the graph

    /// Entry to the bleedout behavior, which is the state a vanilla actor
    /// reaches at zero health before the death clip plays.
    public static let bleedOutStart = "bleedOutStart"
    /// The stand-up out of bleedout, for an actor that recovers instead of dying.
    public static let bleedOutStop = "bleedOutStop"
    /// The death animation itself.
    public static let deathAnim = "DeathAnim"

    /// The get-up out of a knockdown ragdoll, into `GetUpFromRagdoll`.
    public static let getUpStart = "GetUpStart"
    /// The get-up of a corpse that a Reanimate effect raises, out of the ragdoll state.
    public static let getUpBegin = "GetUpBegin"
    /// The clip's mark that the actor has got up.
    public static let getUpEnd = "GetUpEnd"

    /// The action of a kill, whose idle tree picks one of `deathEvents`.
    public static let deathAction = "ActionDeathWait"
    /// The action of a death that goes straight to a ragdoll.
    public static let instantDeathAction = "ActionRagdollInstant"
    /// The events that the idle trees of a death pick from.
    public static let deathEvents = [ragdoll, deathAnim]

    // MARK: - Events observed coming back out

    /// The clip puts the bodies in the world, where they still follow it.
    public static let addRagdollToWorld = "AddRagdollToWorld"
    /// The graph entered its full ragdoll state.
    public static let removeCharacterController = "RemoveCharacterControllerFromWorld"
    /// The plain hand-off, which blends over the controlling modifier's
    /// `m_durationToBlend`.
    public static let ragdoll = "Ragdoll"
    /// The hand-off that asks for no blend at all.
    public static let ragdollInstant = "RagdollInstant"

    /// Every event that hands the skeleton to the physics.
    public static let handOffEvents = [
        removeCharacterController, ragdoll, ragdollInstant
    ]

    /// Whether `name` is a hand-off, and whether it asks for an instant one.
    ///
    /// - Returns: nil when the name is not a hand-off at all; otherwise true
    ///   when the hand-off must skip the blend.
    public static func handOff(_ name: String) -> Bool? {
        guard handOffEvents.contains(name) else { return nil }
        return name == ragdollInstant
    }
}
