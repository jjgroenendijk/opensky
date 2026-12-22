// Frenzy ends the fight its actor is in, as it starts and as it ends.
// See docs/skyrim/magic/archetypes.md#influence.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface

extension CombatFightJoining {
    /// Acts on each actor whose Frenzy started or ended since the last step. `influences` holds
    /// the living actors, so a death ends no Frenzy here.
    func settleFrenzy(
        influences: [ReferenceKey: ActorMagicInfluence],
        hostility: [ReferenceKey: ActorHostility], world: any CombatLoopWorld
    ) {
        let frenzied = Set(influences.filter(\.value.isFrenzied).keys)
        for key in frenzied.subtracting(owner.frenzied).sorted() {
            leaveFight(key, world: world)
        }
        for key in owner.frenzied.subtracting(frenzied).sorted() where influences[key] != nil {
            guard leaveFight(key, world: world) else { continue }
            dropAsTarget(key, hostility: hostility, world: world)
        }
        owner.frenzied = frenzied
    }

    /// Ends `key`'s fight and forgets whom it fought. Its next detection pass finds new foes.
    /// - Returns: true when it was in a fight.
    @discardableResult
    private func leaveFight(_ key: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        guard owner.behaviors[key]?.isEngaged == true else { return false }
        CombatLoopRuntime.FightSteps(owner: owner).endFight(of: key, world: world)
        owner.targets[key] = nil
        owner.targetPicks[key] = nil
        owner.npcAssists[key] = nil
        owner.scannedFoes[key] = nil
        owner.aggroFoePairs = owner.aggroFoePairs.filter { $0.observer != key }
        return true
    }

    /// Nobody fights or flees from `key` any more. One with no other foe leaves combat.
    private func dropAsTarget(
        _ key: ReferenceKey, hostility: [ReferenceKey: ActorHostility], world: any CombatLoopWorld
    ) {
        owner.scannedFoes = owner.scannedFoes.mapValues { $0.filter { $0.target != key } }
        owner.aggroFoePairs = owner.aggroFoePairs.filter { $0.target != key }
        owner.npcAssists = owner.npcAssists.filter { $0.value != key }
        for (attacker, target) in owner.targets.sorted(by: { $0.key < $1.key })
            where target == key
        {
            owner.targets[attacker] = nil
            owner.targetPicks[attacker] = nil
            guard owner.behaviors[attacker]?.isEngaged == true else { continue }
            let fightsOn = hostility[attacker] == .hostile || owner.frenzied.contains(attacker)
                || owner.commanders[attacker] != nil
                || owner.scannedFoes[attacker]?.isEmpty == false
            let staysIn = owner.phase(of: attacker) == .fleeing
                ? knowsAnotherFoe(attacker, isHostileToPlayer: fightsOn, world: world)
                : fightsOn
            if !staysIn {
                CombatLoopRuntime.FightSteps(owner: owner).endFight(of: attacker, world: world)
            }
        }
    }

    /// Whether `key` still has a foe to flee from: one it detects, or one that fights it.
    private func knowsAnotherFoe(
        _ key: ReferenceKey, isHostileToPlayer: Bool, world: any CombatLoopWorld
    ) -> Bool {
        let player = world.combatPlayer.key
        let detected = owner.scannedFoes[key, default: []].map(\.target)
            + owner.aggroFoePairs.filter { $0.observer == key }.map(\.target)
            + (isHostileToPlayer ? [player] : [])
        return detected.contains { world.combatAwareness(of: key, toward: $0).isDetected }
            || owner.targets.contains {
                $0.value == key && owner.behaviors[$0.key]?.isEngaged == true
            }
    }
}
