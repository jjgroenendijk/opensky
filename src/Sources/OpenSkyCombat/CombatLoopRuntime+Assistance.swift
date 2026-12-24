// Assistance: a calm actor near an ally in a fight joins it on the ally's side
// (<https://ck.uesp.net/wiki/AI_Data_Tab>, "Assistance").

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

extension CombatFightJoining {
    /// How far an actor looks for an ally in a fight. OpenSky's value; the wiki names
    /// no range.
    static let assistRadius: Float = 2048

    /// Only living, calm actors within `assistRadius` of an engaged one are asked, and
    /// only about an ally they detect. Perception tracks those pairs for the next step.
    func recruitAssistants(
        among actors: [CombatActorObservation],
        hostility: inout [ReferenceKey: ActorHostility],
        world: any CombatLoopWorld
    ) {
        owner.allyWatchPairs = []
        let player = world.combatPlayer.key
        let helpers = actors.filter { actor in
            !actor.isDead && actor.key != player && owner.commanders[actor.key] == nil
                && hostility[actor.key] == .neutral
                && owner.behaviors[actor.key]?.isEngaged != true
        }
        guard !helpers.isEmpty else { return }
        let fighting = actors.filter { !$0.isDead && owner.behaviors[$0.key]?.isEngaged == true }
        guard !fighting.isEmpty else { return }
        for actor in helpers {
            let near = fighting.filter { other in
                other.key != actor.key
                    && simd_distance(other.feet, actor.feet) <= Self.assistRadius
            }
            for other in near {
                owner.allyWatchPairs.insert(CombatFoePair(observer: actor.key, target: other.key))
            }
            let ally = near.first { other in
                world.combatAwareness(of: actor.key, toward: other.key).isDetected
                    && helps(actor.key, other.key, world: world)
            }
            guard let ally else { continue }
            assist(actor.key, ally: ally.key, hostility: &hostility, world: world)
        }
    }

    private func assist(
        _ helper: ReferenceKey, ally: ReferenceKey,
        hostility: inout [ReferenceKey: ActorHostility], world: any CombatLoopWorld
    ) {
        if fightsPlayerSide(ally) {
            owner.joinFight(helper, assisting: ally)
            hostility[helper] = .hostile
        } else if
            let foe = owner.targets[ally], owner.npcAssists[helper] == nil,
            !helps(helper, foe, world: world)
        {
            // The ally fights an NPC: the helper takes that NPC on, not the player.
            // One that would help that NPC too stays out.
            owner.npcAssists[helper] = foe
            owner.joinedGroups[helper] = ally
            owner.record(.assisted(helper, ally: ally))
        }
    }
}
