// The aggro radius: an actor that is not hostile warns a stranger near it and attacks
// one that comes nearer or stays. docs/skyrim/ai/aggro-radius.md.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import simd

extension CombatFightJoining {
    /// Warns or provokes each actor whose aggro radius the player, a teammate of the
    /// player, or a stranger NPC is inside. An actor whose target left sheathes again.
    func watchAggroRadii(
        _ actors: [CombatActorObservation],
        hostility: inout [ReferenceKey: ActorHostility],
        world: any CombatLoopWorld
    ) {
        AggroWatches(owner: owner).watchAggroRadii(
            actors,
            hostility: &hostility,
            world: world
        )
    }
}

/// Someone a warning actor watches: the player, a teammate of the player, or an NPC.
struct AggroTarget {
    let key: ReferenceKey
    let feet: SIMD3<Float>
    /// The player or a teammate: the reaction test is run against the player.
    var isPlayerSide = true
}

extension CombatFightJoining {
    /// After its target leaves, a warning actor keeps its head on it this long.
    static let aggroLookSeconds: Float = 5

    /// Watches the aggro radii and says the warning lines.
    struct AggroWatches {
        let owner: CombatLoopRuntime

        func watchAggroRadii(
            _ actors: [CombatActorObservation],
            hostility: inout [ReferenceKey: ActorHostility],
            world: any CombatLoopWorld
        ) {
            let player = world.combatPlayer
            let watchers = actors.filter { actor in
                hostility[actor.key] == .neutral && owner.commanders[actor.key] != player.key
                    && !actor.isDead
            }
            guard
                !watchers.isEmpty || !owner.aggroWatches.isEmpty || !owner.aggroFleers.isEmpty
            else { return }
            var targets = [AggroTarget(key: player.key, feet: player.feet)]
            for actor in actors where !actor.isDead {
                let playerSide = owner.commanders[actor.key] == player.key
                targets.append(AggroTarget(
                    key: actor.key,
                    feet: actor.feet,
                    isPlayerSide: playerSide
                ))
            }
            var live: [ReferenceKey: AggroWatch] = [:]
            var attackers: Set<ReferenceKey> = []
            for actor in watchers {
                guard let seen = aggroTarget(of: actor, among: targets, world: world)
                else { continue }
                var watch = owner.aggroWatches[actor.key] ?? AggroWatch()
                if watch.target != seen.target.key {
                    watch = AggroWatch()
                    watch.target = seen.target.key
                    world.raiseCombatEvent(AggroRadiusRule.drawEvent, on: actor.key)
                }
                let step = advance(watch, of: actor, at: seen, world: world)
                if step.outcome == .attacks {
                    attack(seen.target, by: actor.key, hostility: &hostility, world: world)
                    attackers.insert(actor.key)
                    owner.aggroWatches[actor.key] = step.watch
                    continue
                }
                live[actor.key] = step.watch
                world.stopCombatMovement(of: actor.key)
                world.turnCombatActor(
                    actor.key,
                    toward: aimPoint(of: actor, at: seen.target, world: world)
                )
                world.lookCombatActor(actor.key, at: seen.target.key, seconds: nil)
                if step.outcome == .warns {
                    world.sayCombatWarning(by: actor.key, to: seen.target.key)
                }
            }
            for (key, watch) in owner.aggroWatches where live[key] == nil {
                if hostility[key] == .neutral, !attackers.contains(key) {
                    world.raiseCombatEvent(AggroRadiusRule.sheatheEvent, on: key)
                    world.resumeCombatPackage(for: key)
                }
                world.lookCombatActor(
                    key,
                    at: watch.target,
                    seconds: CombatFightJoining.aggroLookSeconds
                )
            }
            owner.aggroWatches = live
            owner.aggroFleers = owner.aggroFleers.intersection(actors.map(\.key))
                .subtracting(live.keys)
        }

        private func advance(
            _ watch: AggroWatch, of actor: CombatActorObservation,
            at seen: (target: AggroTarget, zone: AggroZone), world: any CombatLoopWorld
        ) -> (watch: AggroWatch, outcome: AggroStepOutcome) {
            AggroRadiusRule.advance(
                watch,
                zone: seen.zone,
                by: CombatLoopRuntime.fixedStepSeconds,
                interval: owner.tuning.warnings.warningSeconds,
                awareness: awareness(of: actor.key, toward: seen.target.key, world: world),
                faces: AggroRadiusRule.faces(seen.target.feet, from: actor.feet, yaw: actor.yaw)
            )
        }

        /// The player's side provokes the actor; an NPC target becomes its foe.
        private func attack(
            _ target: AggroTarget, by key: ReferenceKey,
            hostility: inout [ReferenceKey: ActorHostility], world: any CombatLoopWorld
        ) {
            if fleesAtOnce(key, from: target.key, world: world) {
                owner.aggroFleers.insert(key)
            }
            guard target.isPlayerSide else {
                owner.aggroFoePairs.insert(CombatFoePair(observer: key, target: target.key))
                owner.foePairs.insert(CombatFoePair(observer: key, target: target.key))
                return
            }
            if owner.provoke(key) {
                hostility[key] = .hostile
            }
        }

        /// Only Aggression 0 with Confidence 0 flees at once; any other coward starts the
        /// fight and breaks off by its strength.
        private func fleesAtOnce(
            _ key: ReferenceKey, from target: ReferenceKey, world: any CombatLoopWorld
        ) -> Bool {
            guard let temperament = world.combatTemperament(of: key, toward: target)
            else { return false }
            return CombatTemperament.fleesInsteadOfFighting(
                aggression: world.combatAggression(of: key), confidence: temperament.confidence
            )
        }

        /// A bow or crossbow turns the body to where its arrow would meet the target;
        /// a staff, a melee weapon, or a spell faces the target itself.
        func aimPoint(
            of actor: CombatActorObservation, at target: AggroTarget, world: any CombatLoopWorld
        ) -> SIMD3<Float> {
            let hand = world.combatWeapon(of: actor.key).handType
            guard hand == .bow || hand == .crossbow else { return target.feet }
            return world.combatAimPoint(
                of: actor, at: target.feet,
                velocity: owner.archers.targetTracks[target.key]?.velocity ?? .zero
            ) ?? target.feet
        }

        /// The nearest target the actor knows of inside one of its distances, with its
        /// zone. Nil when the actor has no radius. For the player's side the reaction test
        /// is run against the player (`AggroRadiusRule.qualifies`).
        func aggroTarget(
            of actor: CombatActorObservation, among targets: [AggroTarget],
            world: any CombatLoopWorld
        ) -> (target: AggroTarget, zone: AggroZone)? {
            guard let radius = world.combatAggroRadius(of: actor.key) else { return nil }
            let playerReaction = world.combatReaction(toPlayerOf: actor.key) ?? .neutral
            let noticed = targets.filter { target in
                target.key != actor.key
                    && AggroRadiusRule.zone(
                        distance: simd_distance(actor.feet, target.feet), radius: radius
                    ) != .outside
                    && qualifies(
                        target,
                        for: actor.key,
                        playerReaction: playerReaction,
                        world: world
                    )
                    && knows(target.key, observer: actor.key, world: world)
            }
            guard
                let nearest = noticed.min(by: {
                    simd_distance_squared(actor.feet, $0.feet)
                        < simd_distance_squared(actor.feet, $1.feet)
                })
            else { return nil }
            let zone = AggroRadiusRule.zone(
                distance: simd_distance(actor.feet, nearest.feet), radius: radius
            )
            return (nearest, zone)
        }

        /// The actor must notice a new target, and keeps the one it warns for a while.
        private func knows(
            _ target: ReferenceKey, observer: ReferenceKey, world: any CombatLoopWorld
        ) -> Bool {
            let watch = owner.aggroWatches[observer].flatMap { $0.target == target ? $0 : nil }
            return AggroRadiusRule.knows(
                watch ?? AggroWatch(),
                awareness: awareness(of: observer, toward: target, world: world),
                after: CombatLoopRuntime.fixedStepSeconds
            )
        }

        private func awareness(
            of observer: ReferenceKey, toward target: ReferenceKey, world: any CombatLoopWorld
        ) -> AggroAwareness {
            switch world.combatAwareness(of: observer, toward: target).state {
            case .unaware: .unaware
            case .suspicious: .noticed
            case .detected: .detected
            }
        }

        /// An NPC target needs a known reaction, and is skipped once the actor fights it.
        private func qualifies(
            _ target: AggroTarget, for key: ReferenceKey, playerReaction: ActorReaction,
            world: any CombatLoopWorld
        ) -> Bool {
            let pair = CombatFoePair(observer: key, target: target.key)
            guard target.isPlayerSide || !owner.foePairs.contains(pair) else { return false }
            return AggroRadiusRule.qualifies(
                reaction: target.isPlayerSide
                    ? playerReaction : world.combatReaction(of: key, toward: target.key) ?? .ally,
                aggression: world.combatAggression(of: key),
                targetAggression: world.combatAggression(
                    of: target.isPlayerSide ? world.combatPlayer.key : target.key
                )
            )
        }
    }
}

extension CombatLoopRuntime {
    /// A teammate of the player is judged as the player. A guard that is itself a teammate
    /// takes only someone who fights the player or the guard.
    public func wouldAttack(_ target: ReferenceKey, observer: ReferenceKey) -> Bool {
        guard let world else { return false }
        let player = world.combatPlayer.key
        if commanders[observer] == player {
            let foe = combatTarget(of: target)
            guard foe == player || foe == observer else { return false }
        }
        let judged = commanders[target] == player ? player : target
        let reaction = judged == player
            ? world.combatReaction(toPlayerOf: observer) ?? .neutral
            : world.combatReaction(of: observer, toward: judged) ?? .ally
        return AggroRadiusRule.qualifies(
            reaction: reaction, aggression: world.combatAggression(of: observer),
            targetAggression: world.combatAggression(of: judged)
        )
    }

    public func aggroZone(of key: ReferenceKey) -> AggroZone? {
        aggroWatches[key]?.zone
    }
}
