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
    /// The NPCs whose killing swing started out of reach, with the target each closes on.
    /// A kill move can still start until the swing's wind-up ends.
    public internal(set) var killMoveSeekers: [ReferenceKey: ReferenceKey] = [:]
    /// The attack each NPC's pick chose for its swing in progress.
    public internal(set) var pickedAttacks: [ReferenceKey: NPCAttack] = [:]
    /// The NPCs that keep facing their target through a melee attack.
    public internal(set) var attackTracks: [ReferenceKey: CombatAttackTrack] = [:]
}
