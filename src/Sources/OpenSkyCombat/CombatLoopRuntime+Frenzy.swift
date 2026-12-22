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

    /// Nobody fights or flees from `key` any more. One that has no other fight leaves combat.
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
            if owner.phase(of: attacker) == .fleeing || !fightsOn {
                CombatLoopRuntime.FightSteps(owner: owner).endFight(of: attacker, world: world)
            }
        }
    }
}
