// The opponents' half of one fixed step: each engaged actor's machine, movement, clip,
// and blow, landed through the player's own hit path. The members of the combat groups
// fight, nearest to the player first.
// See docs/skyrim/combat/behavior.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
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
            settleRoster(actors, world: world)
            let standing = stances(of: actors, player: world.combatPlayer.key, world: world)
            let influences = standing.influences
            owner.bystanders = standing.ignoring
            let joining = CombatFightJoining(owner: owner)
            joining.settleInfluences(influences, world: world)
            for key in standing.held {
                holdStill(key, world: world)
            }
            joining.dropEndedFlights(world: world)
            joining.watchAggroRadii(actors, hostility: standing.hostility, world: world)
            joining.scan(actors, world: world)
            joining.actOnSight(actors, stances: standing.hostility, world: world)
            owner.judgeWitnesses(world: world)
            let steps = CombatLoopRuntime.GroupSteps(owner: owner, world: world)
            steps.settlePlayer()
            steps.checkTargets()
            steps.settleSearches()
            CombatLoopRuntime.SearchSteps(owner: owner, world: world).advance()
            owner.stepNerves(world: world)
            let fighters = actors.filter {
                !$0.isDead && owner.groups.id(of: $0.key) != nil
                    && !standing.heldOut.contains($0.key)
                    && influences[$0.key]?.refusesCombat != true
            }
            for actor in nearestFirst(fighters, to: world.combatPlayer.feet) {
                driveFighter(actor, influence: influences[actor.key] ?? .none, world: world)
            }
            steps.settlePlayer()
            owner.keepTargetPicks()
            owner.followCommanders(among: actors, influences: influences, world: world)
            return standing.hostility
        }

        private func nearestFirst(
            _ actors: [CombatActorObservation], to feet: SIMD3<Float>
        ) -> [CombatActorObservation] {
            let distances = Dictionary(
                actors.map { ($0.key, simd_distance($0.feet, feet)) }
            ) { first, _ in first }
            return actors.sorted {
                let (one, other) = (distances[$0.key] ?? 0, distances[$1.key] ?? 0)
                return one == other ? $0.key < $1.key : one < other
            }
        }

        /// Drives one fighter at its target. A fight without a target ends, after a running
        /// swing.
        private func driveFighter(
            _ actor: CombatActorObservation, influence: ActorMagicInfluence,
            world: any CombatLoopWorld
        ) {
            let key = actor.key
            // An earlier fighter's blow may have ended this fight.
            guard let group = owner.groups.group(of: key) else { return }
            let steps = CombatLoopRuntime.GroupSteps(owner: owner, world: world)
            let chosen = steps.chooseTarget(of: actor)
            guard chosen != nil || !owner.mayEndFight(key) else {
                CombatLoopRuntime.FightSteps(owner: owner).endFight(of: key, world: world)
                return
            }
            guard
                let target = (chosen ?? owner.targets[key]).flatMap({
                    meleeTarget($0, in: group, world: world)
                })
            else { return }
            guard !owner.bystanders.contains(key) else {
                standBy(actor, target: target, world: world)
                return
            }
            owner.drive(actor: actor, influence: influence, target: target, world: world)
        }

        /// A target that is not loaded stands where the group last knew it.
        private func meleeTarget(
            _ key: ReferenceKey, in group: CombatGroup, world: any CombatLoopWorld
        ) -> MeleeTarget? {
            if key == .player {
                let player = world.combatPlayer
                return MeleeTarget(key: key, feet: player.feet, capsule: player.capsule)
            }
            if let actor = world.combatActor(key: key) {
                return MeleeTarget(key: key, feet: actor.feet, capsule: actor.capsule)
            }
            return world.combatGroups.record(of: key, group: group.id).lastKnown
                .map { MeleeTarget(key: key, feet: $0) }
        }

        /// The dead leave their fights, and so do actors that left the loaded cells, except a
        /// persistent one while its group has a target
        /// (docs/skyrim/actors/unloaded-actors.md#actors-that-are-not-persistent).
        func settleRoster(_ actors: [CombatActorObservation], world: any CombatLoopWorld) {
            var resident = Set<ReferenceKey>(minimumCapacity: actors.count)
            for actor in actors {
                resident.insert(actor.key)
            }
            // Over a snapshot of the keys, not the live view: retiring mutates the
            // dictionary being walked. Sorted so a run is reproducible even though
            // nothing here observes the order.
            owner.settleAway(resident: resident)
            let known = Set(owner.machines.keys).union(owner.groups.ordered.flatMap(\.fighters))
            for key in known.subtracting(resident).sorted()
                where owner.escapes[key]?.isAway != true
            {
                if !owner.groups.targets(of: key).isEmpty, world.combatGroups.staysInFight(key) {
                    owner.dropFighterState(of: key)
                } else {
                    owner.retireBehavior(of: key)
                }
            }
            for actor in actors where actor.isDead {
                owner.groupSteps?.leave(actor.key)
                owner.parkBehavior(of: actor.key)
            }
        }

        /// What the actor's machine is told this step.
        func behaviorInputs(
            of fight: (actor: CombatActorObservation, target: MeleeTarget),
            influence: ActorMagicInfluence,
            reach: (weapon: MeleeWeaponProfile, shoots: Bool), world: any CombatLoopWorld
        ) -> CombatBehaviorInputs {
            let settings = owner.settings
            let (actor, target) = fight
            let group = owner.groups.group(of: actor.key)
            var inputs = CombatBehaviorInputs(
                actorPosition: actor.feet,
                targetPosition: target.feet,
                awareness: awareness(of: target.key, in: group, world: world),
                reach: MeleeSwing.reach(
                    weapon: reach.weapon, settings: settings, actorScale: actor.scale,
                    unarmedReach: actor.unarmedReach
                ),
                healthFraction: world.combatHealthFraction(of: actor.key),
                isTargetAlive: target.key == .player
                    || world.combatActor(key: target.key)?.isDead != true,
                isSearching: group?.isSearching == true,
                influence: influence,
                temperament: owner.temperament(of: actor.key)
            )
            inputs.mayStartCombat = world.combatMayStart(actor.key)
            inputs.isChild = world.combatIsChild(actor.key)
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

        /// What the group's record of the target tells one member.
        private func awareness(
            of target: ReferenceKey, in group: CombatGroup?, world: any CombatLoopWorld
        ) -> CombatAwareness {
            guard let group else { return .unaware }
            let record = world.combatGroups.record(of: target, group: group.id)
            return CombatAwareness(
                state: record.phase == .noticed ? .detected : .unaware,
                lastKnownPosition: record.lastKnown
            )
        }
    }
}

extension CombatLoopRuntime {
    /// Forgets what the fighters knew that are no longer in a fight.
    func keepTargetPicks() {
        let fights = { (key: ReferenceKey) in self.groups.id(of: key) != nil }
        targetPicks.keepOnly(where: fights)
        nerves.keepOnly(where: fights)
        groupFighters.keepOnly(where: fights)
        playerGroup = nil
        unreachables.keepOnly(where: fights)
        holdAreas.keepOnly(where: fights)
        fightAreas.keepOnly(where: fights)
        walkGoals.keepOnly(where: fights)
        sightClocks.keepOnly(where: fights)
        pickups.keepOnly(where: fights)
        escapes.keepOnly(where: fights)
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

    /// Paralysis or a knockdown stops the fighter's own movement. It stays in its fight.
    func holdStill(_ key: ReferenceKey, world: any CombatLoopWorld) {
        guard let phase = owner.machines[key]?.phase, phase != .idle else { return }
        owner.parkBehavior(of: key)
        world.stopCombatMovement(of: key)
        world.resumeCombatPackage(for: key)
    }
}
