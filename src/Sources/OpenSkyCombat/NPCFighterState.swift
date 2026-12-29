import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import simd

/// What each archer holds between steps, by archer.
struct NPCArcherState {
    /// Each target's feet at the last two steps, for an archer's lead.
    var targetTracks: [ReferenceKey: TargetTrack] = [:]
    /// Each archer's drawn shot that waits for the target to enter the firing arc.
    var firingHolds: [ReferenceKey: RangedFiringHold] = [:]
    /// Each caster's newest charged attack spell, from the first check before its release.
    var castChecks: [ReferenceKey: FiringCheck] = [:]
    /// Each archer's shot that its graph plays.
    var graphShots: [ReferenceKey: NPCGraphShot] = [:]

    /// How far apart two actors are when both keep their velocity for a second.
    func distanceSoon(
        from actor: (key: ReferenceKey, feet: SIMD3<Float>),
        to target: (key: ReferenceKey, feet: SIMD3<Float>)
    ) -> Float {
        func ahead(_ side: (key: ReferenceKey, feet: SIMD3<Float>)) -> SIMD3<Float> {
            side.feet + (targetTracks[side.key]?.velocity ?? .zero)
                * CombatEquipmentSituation.secondsAhead
        }
        return simd_distance(ahead(actor), ahead(target))
    }
}

/// What each NPC's swing in progress holds between steps, by attacker.
nonisolated public struct NPCSwingState: Equatable, Sendable {
    /// The attack each NPC's pick chose for its swing in progress.
    public internal(set) var pickedAttacks: [ReferenceKey: NPCAttack] = [:]
    /// What each NPC's graph refused of the swing that starts now.
    var refusals: [ReferenceKey: NPCRefusedAttacks] = [:]
    /// The hand of the blow that lands now.
    var landingHand = MeleeStrikeHand.right
    /// The NPCs whose graph plays the swing, so its hit frames land the blows.
    var graphSwings: Set<ReferenceKey> = []
    /// The NPCs that keep facing their target through a melee attack.
    public internal(set) var attackTracks: [ReferenceKey: CombatAttackTrack] = [:]
}
