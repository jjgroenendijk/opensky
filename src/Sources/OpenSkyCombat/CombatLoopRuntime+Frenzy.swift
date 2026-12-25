// Frenzy ends the fight its actor is in, as it starts and as it ends.
// See docs/skyrim/magic/archetypes.md#influence.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface

extension CombatFightJoining {
    /// Frenzy makes an actor attack everybody, unless somebody leads it: its own Aggression does
    /// not count then (docs/skyrim/ai/hostility.md#teammates-and-commanded-actors).
    func attacksEverybody(_ key: ReferenceKey, influence: ActorMagicInfluence) -> Bool {
        influence.isFrenzied && owner.commanders[key] == nil
            && owner.world?.combatIsTeammate(key) != true
    }

    /// Acts on each actor whose Frenzy started or ended since the last step. `influences` holds
    /// the living actors, so a death ends no Frenzy here.
    func settleFrenzy(
        influences: [ReferenceKey: ActorMagicInfluence], world: any CombatLoopWorld
    ) {
        let frenzied = Set(influences.filter(\.value.isFrenzied).keys)
        for key in frenzied.subtracting(owner.frenzied).sorted() {
            leaveFight(key, world: world)
        }
        for key in owner.frenzied.subtracting(frenzied).sorted() where influences[key] != nil {
            guard leaveFight(key, world: world) else { continue }
            dropAsTarget(key, world: world)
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
    private func dropAsTarget(_ key: ReferenceKey, world: any CombatLoopWorld) {
        owner.scannedFoes = owner.scannedFoes.mapValues { $0.filter { $0.target != key } }
        owner.aggroFoePairs = owner.aggroFoePairs.filter { $0.target != key }
        owner.npcAssists = owner.npcAssists.filter { $0.value != key }
        for (attacker, target) in owner.targets.sorted(by: { $0.key < $1.key })
            where target == key
        {
            owner.targets[attacker] = nil
            owner.targetPicks[attacker] = nil
            guard
                owner.behaviors[attacker]?.isEngaged == true,
                !hasAnotherTarget(attacker, world: world) else { continue }
            CombatLoopRuntime.FightSteps(owner: owner).endFight(of: attacker, world: world)
        }
    }

    /// Whether `key` still has a target: the player on its list, its commander's foe, an NPC
    /// foe it detects, or an actor that fights it.
    private func hasAnotherTarget(_ key: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        let foes = owner.scannedFoes[key, default: []].map(\.target)
            + owner.aggroFoePairs.filter { $0.observer == key }.map(\.target)
        return owner.playerListers.contains(key) || owner.commanders[key] != nil
            || foes.contains { world.combatAwareness(of: key, toward: $0).isDetected }
            || owner.targets.contains {
                $0.value == key && owner.behaviors[$0.key]?.isEngaged == true
            }
    }
}
