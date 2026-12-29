// The opponents' half of one fixed step: each engaged actor's machine, movement, clip,
// and blow, landed through the player's own hit path. Engaged means living, not the
// player or its ally, and hostile or pushed in. Nearest first; past
// `maximumFightingPlayer`, no actor starts a fight with the player, and those are counted.
// See docs/skyrim/combat/behavior.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd

extension CombatLoopRuntime {
    /// Advances every engaged actor by one fixed step and acts on what each did.
    /// - Returns: the hostility read for each living actor, so the step asks once.
    @discardableResult
    func driveBehaviors(world: any CombatLoopWorld) -> [ReferenceKey: ActorHostility] {
        BehaviorDrive(owner: self).driveBehaviors(world: world)
    }

    /// One actor: build what it knows, step its machine, act on the answer. The
    /// target is the player or its ally for a foe, and a foe for an ally.
    func drive(
        actor: CombatActorObservation,
        influence: ActorMagicInfluence,
        target: MeleeTarget,
        world: any CombatLoopWorld
    ) {
        BehaviorStrikes(owner: self).drive(
            actor: actor,
            influence: influence,
            target: target,
            world: world
        )
    }

    /// Yaw from `origin` toward `target` in the locomotion bridge's convention,
    /// falling back to the placement facing when the two are on the same spot.
    func facing(
        from origin: SIMD3<Float>,
        toward target: SIMD3<Float>,
        fallback: Float
    ) -> Float {
        let offset = target - origin
        guard simd_length_squared(SIMD2(offset.x, offset.y)) > 1e-6 else { return fallback }
        return atan2f(offset.y, offset.x)
    }
}

/// How the living actors stand toward the fight this step.
private struct CombatStances {
    var hostility: [ReferenceKey: ActorHostility] = [:]
    var influences: [ReferenceKey: ActorMagicInfluence] = [:]
    /// The actors in a fight that do nothing for it.
    var ignoring: Set<ReferenceKey> = []
    var heldOut: Set<ReferenceKey> = []
    /// The actors that stand still this step, in roster order.
    var held: [ReferenceKey] = []
}

/// An actor that may fight this step. It names its place in the roster, because an
/// observation is large and the list is sorted.
private struct FightCandidate {
    let index: Int
    let key: ReferenceKey
    let distance: Float
    let influence: ActorMagicInfluence
    /// The nearest NPC the actor fights, if any.
    let foe: MeleeTarget?
    let isHostile: Bool

    /// It would fight the player and nobody else.
    var wantsPlayer: Bool {
        isHostile && foe == nil
    }
}

/// Whom one actor may fight this step.
private struct TargetChoices {
    /// The player's allies.
    let allies: [MeleeTarget]
    /// The nearest NPC the actor fights, if any.
    let foe: MeleeTarget?
    /// The actor fights the player's side: it is hostile, frenzied, or pushed in.
    var fightsPlayer = false
    /// The player is on the actor's target list. Hostility alone does not put it there.
    var listsPlayer = false
    let influence: ActorMagicInfluence
}

extension CombatLoopRuntime {
    /// What one fighter knows this step: its blocks, bash, place, reach, and picked attack.
    struct BehaviorInputReads {
        let owner: CombatLoopRuntime
    }

    /// One fighter's step acted out: its movement, casts, swings, kill moves, and blows.
    struct BehaviorStrikes {
        let owner: CombatLoopRuntime
    }

    /// Drives each fighter's behaviour: targets, inputs, movement, and swings.
    struct BehaviorDrive {
        let owner: CombatLoopRuntime

        @discardableResult
        func driveBehaviors(world: any CombatLoopWorld) -> [ReferenceKey: ActorHostility] {
            let actors = world.combatActors()
            settleRoster(actors)
            owner.notePlayerTargets(world: world)
            let player = world.combatPlayer
            let standing = stances(of: actors, player: player.key, world: world)
            var hostility = standing.hostility
            let (influences, heldOut) = (standing.influences, standing.heldOut)
            owner.bystanders = standing.ignoring
            for key in standing.held {
                holdStill(key, world: world)
            }
            let joining = CombatFightJoining(owner: owner)
            joining.settleFrenzy(influences: influences, world: world)
            joining.watchAggroRadii(actors, hostility: &hostility, world: world)
            joining.recruitAssistants(among: actors, hostility: &hostility, world: world)
            joining.scanFoes(actors, world: world)
            let foes = joining.actorFoes(among: actors, world: world)
            var candidates: [FightCandidate] = []
            for (index, actor) in actors.enumerated() {
                guard
                    let stance = hostility[actor.key], !owner.sidesWithPlayer(actor.key)
                else { continue }
                let influence = influences[actor.key] ?? .none
                let foe = foes[actor.key]
                guard
                    fights(actor.key, stance: stance, influence: influence, hasFoe: foe != nil),
                    !heldOut.contains(actor.key) else { continue }
                candidates.append(FightCandidate(
                    index: index, key: actor.key,
                    distance: simd_distance(actor.feet, player.feet), influence: influence,
                    foe: foe, isHostile: stance == .hostile
                ))
            }
            candidates.sort {
                $0.distance == $1.distance ? $0.key < $1.key : $0.distance < $1.distance
            }
            let allies = playerAllies(among: actors)
            let driven = admitted(candidates)
            if owner.playerListers.contains(where: { !isEngaged($0) }) {
                owner.playerListers = owner.playerListers.filter { isEngaged($0) }
            }
            for fighter in driven {
                let choices = TargetChoices(
                    allies: allies, foe: fighter.foe, fightsPlayer: fighter.isHostile,
                    influence: fighter.influence
                )
                driveFighter(actors[fighter.index], choices: choices, player: player, world: world)
            }
            owner.keepTargetPicks(of: driven.map(\.key))
            guard !owner.commanders.isEmpty else { return hostility }
            owner.driveAllies(
                among: actors,
                foes: BehaviorDrive.meleeTargets(
                    driven.filter { isEngaged($0.key) }.map { actors[$0.index] }
                ),
                influences: influences, world: world
            )
            return hostility
        }

        /// Drives one fighter at its target. A fight without a target ends.
        private func driveFighter(
            _ actor: CombatActorObservation, choices: TargetChoices, player: MeleeAttacker,
            world: any CombatLoopWorld
        ) {
            var choices = choices
            let unseen = owner.engagesWithoutPerceiving(actor.key)
                && !owner.retaliating.contains(actor.key)
            choices.fightsPlayer = choices.fightsPlayer || unseen
                || CombatFightJoining(owner: owner)
                .attacksEverybody(actor.key, influence: choices.influence)
            choices.listsPlayer = owner.listsPlayer(actor.key, player: player.key, world: world)
            let picked = target(of: actor, player: player, choices: choices, world: world)
            guard picked.key != player.key || choices.listsPlayer || !owner.mayEndFight(actor.key)
            else {
                CombatLoopRuntime.FightSteps(owner: owner).endFight(of: actor.key, world: world)
                return
            }
            let target = repick(actor.key, picked: picked, choices: choices, player: player)
            guard !owner.bystanders.contains(actor.key) else {
                standBy(actor, target: target, influence: choices.influence, world: world)
                return
            }
            owner.drive(actor: actor, influence: choices.influence, target: target, world: world)
        }

        /// The living allies of the player, as targets.
        func playerAllies(among actors: [CombatActorObservation]) -> [MeleeTarget] {
            guard !owner.commanders.isEmpty else { return [] }
            return BehaviorDrive
                .meleeTargets(actors.filter { !$0.isDead && owner.sidesWithPlayer($0.key) })
        }

        /// Whether an actor that is free to fight does: it is hostile to the player, frenzied,
        /// pushed in, or has an NPC foe.
        func fights(
            _ key: ReferenceKey, stance: ActorHostility, influence: ActorMagicInfluence,
            hasFoe: Bool
        ) -> Bool {
            guard !influence.refusesCombat else { return false }
            return stance == .hostile || hasFoe || owner.engagesWithoutPerceiving(key)
                || CombatFightJoining(owner: owner)
                .attacksEverybody(key, influence: influence)
        }

        /// Retires the machines of actors that left and parks those of the dead.
        func settleRoster(_ actors: [CombatActorObservation]) {
            var resident = Set<ReferenceKey>(minimumCapacity: actors.count)
            for actor in actors {
                resident.insert(actor.key)
            }
            // Over a snapshot of the keys, not the live view: retiring mutates the
            // dictionary being walked. Sorted so a run is reproducible even though
            // nothing here observes the order.
            for key in owner.machines.keys.filter({ !resident.contains($0) }).sorted() {
                owner.retireBehavior(of: key)
            }
            for actor in actors where actor.isDead {
                owner.parkBehavior(of: actor.key)
            }
        }

        static func meleeTargets(
            _ actors: some Sequence<CombatActorObservation>
        ) -> [MeleeTarget] {
            actors.map { MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule) }
        }

        /// A foe of the player fights the nearest of the listed player, the player's allies it
        /// has seen, and its NPC foe. An actor that is no foe of the player fights its NPC foe.
        /// A script's `StartCombat` keeps it on the player. The player is also the answer when
        /// there is no target.
        fileprivate func target(
            of actor: CombatActorObservation,
            player: MeleeAttacker,
            choices: TargetChoices,
            world: any CombatLoopWorld
        ) -> MeleeTarget {
            let you = MeleeTarget(key: player.key, feet: player.feet, capsule: player.capsule)
            if !choices.fightsPlayer, let foe = choices.foe {
                return foe
            }
            guard
                !owner.isForcedOntoPlayer(actor.key),
                choices.foe != nil || !choices.allies.isEmpty
            else { return you }
            let seen = choices.allies.filter {
                world.combatAwareness(of: actor.key, toward: $0.key).isDetected
            }
            // An undetected player does not pull the actor away from a foe it fights.
            let knowsPlayer = choices.listsPlayer && (
                choices.foe == nil || owner.isSentAtPlayer(actor.key)
                    || world.combatAwareness(of: actor.key, toward: player.key).isDetected
            )
            let options = (knowsPlayer ? [you] : []) + seen + (choices.foe.map { [$0] } ?? [])
            // An ally it fights stays its target when it loses sight of it.
            let lost = choices.allies.first { $0.key == owner.targets[actor.key] }
            return CombatAllyRule.nearest(options, to: actor.feet) ?? lost ?? you
        }

        /// The target is picked again at once when it is no longer valid, else 1 second after
        /// the last pick, or 3 seconds after a pick that changed it
        /// (docs/skyrim/combat/loop.md#npc-foes).
        fileprivate func repick(
            _ key: ReferenceKey, picked: MeleeTarget, choices: TargetChoices, player: MeleeAttacker
        ) -> MeleeTarget {
            let you = MeleeTarget(key: player.key, feet: player.feet, capsule: player.capsule)
            var valid = choices.foe.map { [$0] } ?? []
            if choices.fightsPlayer || valid.isEmpty {
                valid.insert(contentsOf: choices.allies, at: 0)
                if choices.listsPlayer {
                    valid.insert(you, at: 0)
                }
            }
            // Without a target the actor picks again as soon as it has one.
            guard valid.contains(where: { $0.key == picked.key }) else {
                owner.targetPicks[key] = nil
                return picked
            }
            let step = CombatLoopRuntime.fixedStepSeconds
            if
                var kept = owner.targetPicks[key], kept.wait - step > 0,
                !owner.isForcedOntoPlayer(key),
                let current = valid.first(where: { $0.key == kept.target })
            {
                kept.wait -= step
                owner.targetPicks[key] = kept
                return current
            }
            let changed = owner.targetPicks[key].map { $0.target != picked.key } ?? false
            owner.targetPicks[key] = CombatTargetPick(
                target: picked.key,
                wait: changed ? CombatTargetPick.changedSeconds : CombatTargetPick.keptSeconds
            )
            return picked
        }

        /// What the actor's machine is told this step.
        func behaviorInputs(
            of fight: (actor: CombatActorObservation, target: MeleeTarget),
            influence: ActorMagicInfluence,
            reach: (weapon: MeleeWeaponProfile, shoots: Bool), world: any CombatLoopWorld
        ) -> CombatBehaviorInputs {
            let settings = owner.settings
            let (actor, target) = fight
            var inputs = CombatBehaviorInputs(
                actorPosition: actor.feet,
                targetPosition: target.feet,
                awareness: world.combatAwareness(of: actor.key, toward: target.key),
                reach: MeleeSwing.reach(
                    weapon: reach.weapon, settings: settings, actorScale: actor.scale,
                    unarmedReach: actor.unarmedReach
                ),
                healthFraction: world.combatHealthFraction(of: actor.key),
                isTargetAlive: true,
                isForced: owner.engagesWithoutPerceiving(actor.key),
                influence: influence,
                temperament: world.combatTemperament(of: actor.key, toward: target.key)
            )
            inputs.mayStartCombat = world.combatMayStart(actor.key)
            inputs.fleesAtOnce = owner.aggroFleers.contains(actor.key)
                || world.combatFleesInsteadOfFighting(actor.key)
            if reach.shoots {
                let range = BehaviorInputReads(owner: owner).archerRange(
                    of: actor, against: target, world: world
                )
                inputs.archery = range
                // The machine closes to its striking distance, which is the reach less the slack.
                let slack = owner.machines[actor.key]?.machine.settings.reachSlack
                    ?? CombatBehaviorSettings.standard.reachSlack
                inputs.reach = range.preferred + slack
            }
            BehaviorStrikes(owner: owner).fillPathInputs(
                &inputs, of: actor.key, toward: target.key, world: world
            )
            inputs.facingError = BehaviorStrikes(owner: owner).facingError(
                of: actor,
                toward: target.feet
            )
            inputs.flies = world.combatFlies(actor.key)
            inputs.canChain = reach.weapon.handType.isOneHandedMelee
            // A shot its graph still plays holds the next attack, as the game waits for the
            // attack state to return to 0.
            inputs.weaponOut = owner.drawState(of: actor.key) == .drawn
                && world.combatGraphIsAttackReady(actor.key) ?? true
                && owner.archers.graphShots[actor.key] == nil
                && owner.archers.firingHolds[actor.key] == nil
            inputs.targetIsStaggered = owner.machines[target.key]?.phase == .staggered
            inputs.actorRadius = actor.capsule.radius * actor.scale
            inputs.targetVelocity = owner.archers.targetTracks[target.key]?.velocity ?? .zero
            let player = world.combatPlayer
            inputs.targetIsPlayer = target.key == player.key
            inputs.targetYaw = inputs.targetIsPlayer ? player.facing
                : world.combatActor(key: target.key)?.yaw
            BehaviorInputReads(owner: owner).fillBlockInputs(&inputs, of: fight, world: world)
            BehaviorInputReads(owner: owner).fillApproachInputs(&inputs, of: fight, world: world)
            BehaviorInputReads(owner: owner).fillPlaceInputs(&inputs, of: fight, world: world)
            return inputs
        }
    }
}

extension CombatLoopRuntime {
    /// Forgets the target picks of actors that are no longer driven.
    func keepTargetPicks(of driven: [ReferenceKey]) {
        let kept = Set(driven)
        targetPicks.keepOnly { kept.contains($0) }
        groupFighters.keepOnly { kept.contains($0) }
        playerGroup = nil
        unreachables.keepOnly { kept.contains($0) }
        let fights = { (key: ReferenceKey) in
            kept.contains(key) && self.machines[key]?.isEngaged == true
        }
        holdAreas.keepOnly(where: fights)
        fightAreas.keepOnly(where: fights)
        walkGoals.keepOnly(where: fights)
        sightClocks.keepOnly(where: fights)
        pickups.keepOnly(where: fights)
    }
}

extension Dictionary {
    /// Drops the entries whose key does not pass. It builds nothing when all pass, which is
    /// nearly every step of a fight.
    fileprivate mutating func keepOnly(where passes: (Key) -> Bool) {
        guard !keys.allSatisfy(passes) else { return }
        self = filter { passes($0.key) }
    }
}

extension CombatLoopRuntime.BehaviorDrive {
    /// How each living actor other than the player stands toward the fight.
    fileprivate func stances(
        of actors: [CombatActorObservation], player: ReferenceKey, world: any CombatLoopWorld
    ) -> CombatStances {
        var stances = CombatStances()
        stances.hostility.reserveCapacity(actors.count)
        stances.influences.reserveCapacity(actors.count)
        for actor in actors where !actor.isDead && actor.key != player {
            stances.hostility[actor.key] = world.combatHostility(of: actor.key)
            let influence = world.combatInfluence(of: actor.key)
            stances.influences[actor.key] = influence
            let isHeldOut = world.combatIsHeldOut(actor.key)
            if isHeldOut {
                stances.heldOut.insert(actor.key)
            } else if world.combatIgnoredByPackage(actor.key) {
                stances.ignoring.insert(actor.key)
            }
            if isHeldOut || influence.refusesCombat {
                stances.held.append(actor.key)
            }
        }
        return stances
    }

    /// The candidates that may fight this step: an actor that already fights, one with
    /// another foe, and new foes of the player up to the limit.
    fileprivate func admitted(_ candidates: [FightCandidate]) -> [FightCandidate] {
        let joins = candidates.map { $0.wantsPlayer && !isEngaged($0.key) }
        var fighting = zip(candidates, joins).count { $0.wantsPlayer && !$1 }
        var refused = 0
        var admitted: [FightCandidate] = []
        admitted.reserveCapacity(candidates.count)
        for (candidate, isJoining) in zip(candidates, joins) {
            guard isJoining else {
                admitted.append(candidate)
                continue
            }
            guard fighting < CombatLoopRuntime.maximumFightingPlayer else {
                refused += 1
                continue
            }
            fighting += 1
            admitted.append(candidate)
        }
        owner.noteCrowdedOut(refused)
        return admitted
    }

    fileprivate func isEngaged(_ key: ReferenceKey) -> Bool {
        owner.machines[key]?.isEngaged == true
    }

    /// Calm, Paralysis, or a knockdown ends the fight's own movement, and the package goes on.
    func holdStill(_ key: ReferenceKey, world: any CombatLoopWorld) {
        guard let phase = owner.machines[key]?.phase, phase != .idle else { return }
        owner.parkBehavior(of: key)
        world.stopCombatMovement(of: key)
        world.resumeCombatPackage(for: key)
    }
}
