// Allies: an actor a spell put under a commander. It joins its commander's group in a fight
// (docs/skyrim/combat/groups.md#summons) and walks after it between fights. See
// `CombatAllyRule`.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopRuntime {
    /// Puts `actor` under `commander`.
    public func command(
        _ actor: ReferenceKey, by commander: ReferenceKey, isRaised: Bool = false
    ) {
        commanders[actor] = commander
        if isRaised {
            raised.insert(actor)
        } else {
            raised.remove(actor)
        }
    }

    /// The player commands `key`, and `key` is not angry with the player.
    func sidesWithPlayer(_ key: ReferenceKey) -> Bool {
        commanders[key] == .player && hostility(of: key) != .hostile
    }

    /// Ends `actor`'s service: its fight and its walk stop.
    public func dismiss(_ actor: ReferenceKey) {
        guard commanders.removeValue(forKey: actor) != nil else { return }
        raised.remove(actor)
        parkBehavior(of: actor)
        world?.stopCombatMovement(of: actor)
        world?.resumeCombatPackage(for: actor)
        retireBehavior(of: actor)
    }

    /// The allies of `commander`, in key order.
    func allies(of commander: ReferenceKey) -> [ReferenceKey] {
        commanders.filter { $0.value == commander }.keys.sorted()
    }

    /// Every ally that is in no fight walks after its commander.
    func followCommanders(
        among actors: [CombatActorObservation],
        influences: [ReferenceKey: ActorMagicInfluence], world: any CombatLoopWorld
    ) {
        guard !commanders.isEmpty else { return }
        AllyDrive(owner: self).followCommanders(
            among: actors, influences: influences, world: world
        )
    }
}

extension CombatLoopRuntime {
    /// Walks the allies after their commanders between fights.
    struct AllyDrive {
        let owner: CombatLoopRuntime

        func followCommanders(
            among actors: [CombatActorObservation],
            influences: [ReferenceKey: ActorMagicInfluence], world: any CombatLoopWorld
        ) {
            for actor in actors where !actor.isDead {
                guard
                    let commander = owner.commanders[actor.key],
                    owner.groups.id(of: actor.key) == nil,
                    influences[actor.key]?.refusesCombat != true,
                    commander != .player || owner.sidesWithPlayer(actor.key),
                    let home = commander == .player
                    ? world.combatPlayer.feet : actors.first(where: { $0.key == commander })?.feet
                else { continue }
                // A spell's ally is a summon, so the summon distances narrow the leash.
                let distance = min(
                    owner.combatAI.followDistance(leaderIsPlayer: commander == .player),
                    owner.combatAI.summonFollowFar
                )
                follow(actor, to: home, within: distance, world: world)
            }
        }

        /// A walk is asked for again only when the commander has moved on from its end.
        func follow(
            _ actor: CombatActorObservation, to home: SIMD3<Float>, within distance: Float,
            world: any CombatLoopWorld
        ) {
            guard
                let point = CombatAllyRule.followPoint(
                    ally: actor.feet, commander: home, followDistance: distance,
                    keep: owner.combatAI.summonFollowNear
                )
            else {
                if owner.following.removeValue(forKey: actor.key) != nil {
                    world.stopCombatMovement(of: actor.key)
                }
                return
            }
            if
                let walking = owner.following[actor.key],
                simd_distance(walking, point) < CombatAllyRule.keepDistance
            {
                return
            }
            if world.moveCombatActor(actor.key, to: point) {
                owner.following[actor.key] = point
            }
        }
    }
}
