import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// What each archer holds between steps, by archer.
struct NPCArcherState {
    /// Each target's feet at the last two steps, for an archer's lead.
    var targetTracks: [ReferenceKey: TargetTrack] = [:]
    /// Each archer's drawn shot that waits for the target to enter the firing arc.
    var firingHolds: [ReferenceKey: RangedFiringHold] = [:]
    /// Each archer's shot that its graph plays.
    var graphShots: [ReferenceKey: NPCGraphShot] = [:]
}

/// What each NPC's swing in progress holds between steps, by attacker.
nonisolated public struct NPCSwingState: Equatable, Sendable {
    /// The attack each NPC's pick chose for its swing in progress.
    public internal(set) var pickedAttacks: [ReferenceKey: NPCAttack] = [:]
    /// The hand of the blow that lands now.
    var landingHand = MeleeStrikeHand.right
    /// The NPCs that keep facing their target through a melee attack.
    public internal(set) var attackTracks: [ReferenceKey: CombatAttackTrack] = [:]
}
