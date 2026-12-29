// Frenzy ends the fight its actor is in, as it starts and as it ends. Calm ends it as it starts.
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

    /// Acts on each actor whose Frenzy or Calm started or ended since the last step.
    /// `influences` holds the living actors, so a death ends no Frenzy here.
    func settleInfluences(
        _ influences: [ReferenceKey: ActorMagicInfluence], world: any CombatLoopWorld
    ) {
        let frenzied = Set(influences.filter(\.value.isFrenzied).keys)
        for key in frenzied.subtracting(owner.frenzied).sorted() {
            leaveFight(key, world: world)
        }
        for key in owner.frenzied.subtracting(frenzied).sorted()
            where influences[key] != nil && leaveFight(key, world: world)
        {
            owner.groups.dropEverywhere(key)
        }
        owner.frenzied = frenzied
        let calmed = Set(influences.filter(\.value.isCalmed).keys)
        for key in calmed.subtracting(owner.calmed).sorted()
            where leaveFight(key, world: world)
        {
            owner.groups.dropEverywhere(key)
        }
        owner.calmed = calmed
    }

    /// Ends `key`'s fight. Its next detection pass finds new foes.
    /// - Returns: true when it was in a fight.
    @discardableResult
    private func leaveFight(_ key: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        guard owner.groups.id(of: key) != nil else { return false }
        CombatLoopRuntime.FightSteps(owner: owner).endFight(of: key, world: world)
        owner.scans[key] = nil
        owner.fightRests[key] = nil
        return true
    }
}
