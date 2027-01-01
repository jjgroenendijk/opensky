// One engaged actor's step: its machine's inputs, its swing, its magic, and where
// the blow lands. See docs/skyrim/combat/behavior.md.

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

extension CombatLoopRuntime.BehaviorStrikes {
    func drive(
        actor: CombatActorObservation,
        influence: ActorMagicInfluence,
        target: MeleeTarget,
        world: any CombatLoopWorld
    ) {
        note(actor.key, fighting: target.key)
        let holding = CombatLoopRuntime.AreaHolding(owner: owner)
        holding.advance(actor, target: target.key, world: world)
        holding.advanceFightArea(of: actor, against: target, world: world)
        CombatLoopRuntime.WeaponPickups(
            owner: owner, world: world, actor: actor, target: target
        ).advance()
        guard owner.pickups[actor.key]?.isAtItem != true else { return }
        let (right, left) = weapons(of: actor.key, world: world)
        let shoots = right.handType.isRanged
        let reachWeapon = right.holdsWeapon
            ? owner.strikes[actor.key]?.weapon(right: right, left: left) ?? right : left ?? right
        track(target)
        let reads = CombatLoopRuntime.BehaviorInputReads(owner: owner)
        var inputs = CombatLoopRuntime.BehaviorDrive(owner: owner).behaviorInputs(
            of: (actor, target), influence: influence,
            reach: (weapon: reachWeapon, shoots: shoots), world: world
        )
        fill(&inputs, of: (actor, target), weapons: (right, left), world: world)
        if redrawRefusedSwing(of: actor, at: target, weapons: (right, left), world: world) {
            owner.parkBehavior(of: actor.key)
            return
        }
        let step = CombatLoopRuntime.FightSteps(owner: owner)
            .stepBehavior(of: actor.key, inputs: inputs)
        markReach(of: (actor, target), failedAdvance: step.move?.failedAdvance, world: world)
        let bashing = owner.machines[actor.key]?.isBashing == true
        let swing = bashing ? NPCSwing(hand: .right, weapons: [right], shoots: false)
            : swing(of: actor.key, started: step, right: right, left: left)
        trackAttack(
            by: actor, at: target,
            attack: (step.startedAttack && !shoots, inputs.reach), world: world
        )
        if step.startedAttack {
            owner.swings.refusals[actor.key] = nil
        }
        if step.startedBash {
            reads.startBash(by: actor, at: target, world: world)
        } else if step.startedAttack, startSwing(swing, by: actor, at: target, world: world) {
            owner.parkBehavior(of: actor.key)
            return
        }
        if !endsAll(actor.key) {
            CombatLoopRuntime.FighterMagicSteps(
                owner: owner, world: world, actor: actor, target: target, inputs: inputs
            ).run()
        }
        if influence.isEthereal {
            owner.archers.firingHolds[actor.key] = nil
        } else {
            land(
                (swing: swing, bow: shoots ? right : nil), of: (actor, target),
                contact: step.reachedContact, world: world
            )
        }
        if step.endedPursuit {
            world.resumeCombatPackage(for: actor.key)
        }
        steer((actor, target), by: step, inputs: inputs, world: world)
    }

    /// The weapon of each hand. Nothing in the left hand strikes beside a bow.
    private func weapons(
        of key: ReferenceKey, world: any CombatLoopWorld
    ) -> (right: MeleeWeaponProfile, left: MeleeWeaponProfile?) {
        let right = world.combatWeapon(of: key)
        return (right, right.handType.isRanged ? nil : world.combatLeftWeapon(of: key))
    }

    /// What the attack loops and the movement loop read beside the basic inputs.
    private func fill(
        _ inputs: inout CombatBehaviorInputs,
        of fight: (actor: CombatActorObservation, target: MeleeTarget),
        weapons: (right: MeleeWeaponProfile, left: MeleeWeaponProfile?),
        world: any CombatLoopWorld
    ) {
        let (actor, target) = fight
        let reads = CombatLoopRuntime.BehaviorInputReads(owner: owner)
        inputs.castingHands = owner.magics[actor.key]?.castingHands ?? []
        inputs.holdsWeapon = weapons.right.holdsWeapon
        inputs.holdsLeftWeapon = weapons.left != nil
        inputs.fightsBareHanded = owner.weaponChoices[actor.key]?.fightsBareHanded ?? false
        inputs.leftHandFirst = owner.weaponChoices[actor.key]?.leftHandFirst ?? false
        if !weapons.right.handType.isRanged {
            reads.addMeleeGate(
                to: &inputs, of: (actor.key, target.key), weapons: weapons, world: world
            )
        }
        reads.fillMoveInputs(&inputs, of: fight, world: world)
        inputs.weaponOut = inputs.weaponOut && !endsAll(actor.key)
    }

    /// The fighter ends what it does to pick something up.
    private func endsAll(_ key: ReferenceKey) -> Bool {
        owner.pickups[key]?.isArriving == true
    }

    /// The step's movement, unless the fighter goes back into its area.
    private func steer(
        _ fight: (actor: CombatActorObservation, target: MeleeTarget),
        by step: CombatBehaviorStep, inputs: CombatBehaviorInputs, world: any CombatLoopWorld
    ) {
        let (actor, target) = fight
        let dodge = CombatLoopRuntime.DodgeSteps(
            owner: owner, world: world, actor: actor, target: target.key
        )
        guard owner.pickups[actor.key]?.run == nil else {
            dodge.forget()
            return
        }
        guard !dodge.advance(startsMove: step.move?.order != nil) else { return }
        let escape = CombatLoopRuntime.EscapeSteps(
            owner: owner, world: world, actor: actor, target: target
        )
        guard !escape.advance() else { return }
        let holding = CombatLoopRuntime.AreaHolding(owner: owner)
        if owner.holdAreas[actor.key] == nil {
            // The first step of a fight already walks, so its area must count by now.
            holding.advance(actor, target: target.key, world: world)
        }
        let movesNext = step.command != nil || step.move != nil
        let isBack = holding.goesBack(actor, movesNext: movesNext, world: world)
            || holding.runsBack(actor, world: world)
        guard !isBack else {
            CombatLoopRuntime.SearchSteps(owner: owner, world: world).breakOff(actor.key)
            owner.places[target.key]?.free(actor.key)
            owner.keepingPlayerGroup {
                owner.updateBehavior(of: actor.key) { $0.moves.reset() }
            }
            return
        }
        guard owner.machines[actor.key]?.phase != .searching else {
            CombatLoopRuntime.SearcherSteps(
                owner: owner, world: world, actor: actor, radius: inputs.actorRadius
            ).advance()
            return
        }
        if let move = step.move {
            CombatLoopRuntime.FighterMoves(
                owner: owner, world: world, actor: actor, target: target, inputs: inputs
            ).carryOut(move)
        } else if let command = step.command {
            route(command, pace: step.pace, actor: actor.key, world: world)
        }
    }

    /// One step of what the driven actor holds between steps: its target, its recoil,
    /// and the age of a shot its graph plays.
    private func note(_ actor: ReferenceKey, fighting target: ReferenceKey) {
        owner.setTarget(target, of: actor)
        if let shot = owner.archers.graphShots[actor] {
            owner.archers.graphShots[actor] = shot.aged(by: CombatLoopRuntime.fixedStepSeconds)
        }
        if owner.recoilers[actor] != nil, !owner.isRecoiling(actor) {
            owner.recoilers.removeValue(forKey: actor)
        }
    }

    /// At contact a melee swing without a graph strikes, and an archer's drawn shot is held until
    /// it may fire.
    private func land(
        _ blow: (swing: NPCSwing, bow: MeleeWeaponProfile?),
        of pair: (actor: CombatActorObservation, target: MeleeTarget),
        contact: Bool, world: any CombatLoopWorld
    ) {
        let (actor, target) = pair
        guard let bow = blow.bow else {
            owner.archers.firingHolds[actor.key] = nil
            guard contact else { return }
            payHitFrame(of: actor.key, world: world)
            for (index, swung) in blow.swing.weapons.enumerated() {
                owner.swings.landingHand = blow.swing.hand.hand(ofWeapon: index)
                resolveContact(actor: actor, weapon: swung, target: target, world: world)
            }
            return
        }
        if contact {
            owner.archers.firingHolds[actor.key] = RangedFiringHold()
        }
        holdFire(of: actor, at: target, bow: bow, world: world)
    }

    /// Fires a held shot once the archer faces the target; it turns toward it until then.
    func holdFire(
        of actor: CombatActorObservation, at target: MeleeTarget,
        bow: MeleeWeaponProfile, world: any CombatLoopWorld
    ) {
        guard var hold = owner.archers.firingHolds[actor.key] else { return }
        // The hold counts from the graph's full draw.
        if owner.archers.graphShots[actor.key]?.isDrawn == false {
            aim(actor.key, at: target.feet, world: world)
            return
        }
        hold.pickHold {
            CombatLoopRuntime.BehaviorInputReads(owner: owner)
                .archerRange(of: actor, against: target, world: world)
                .hold(distance: simd_distance(actor.feet, target.feet), unit: owner.unitRoll())
        }
        hold.releaseSeconds = hold.releaseSeconds ?? world.combatGraphSeconds(
            until: ArcheryGraphNames.arrowRelease, after: ArcheryGraphNames.attackRelease,
            on: actor.key
        )
        var held = fireLine(of: actor, at: target, weapon: .bow(bow))
        held.releaseSeconds = hold.releaseSeconds ?? 0
        let decision = hold.step(
            facing: world.combatShotFacing(held),
            deltaTime: CombatLoopRuntime.fixedStepSeconds,
            test: { aimsNormally in
                guard owner.groupNotices(target.key, for: actor.key) else { return .lost }
                var line = held
                line.aimsNormally = aimsNormally
                line.variance = NPCArcheryAim.aimVariance
                let range = CombatLoopRuntime.BehaviorInputReads(owner: owner)
                    .archerRange(of: actor, against: target, world: world)
                return world.testCombatShot(line, within: range.longest + range.radius)
            }
        )
        switch decision {
        case .hold:
            owner.archers.firingHolds[actor.key] = hold
            aim(actor.key, at: target.feet, world: world)
        case .giveUp:
            // The interrupt reaches no bow state, so the archer keeps its draw and picks a new
            // hold.
            owner.archers.firingHolds[actor.key] = RangedFiringHold()
        case .fire:
            owner.archers.firingHolds[actor.key] = nil
            var shot = CombatArrowShot(shooter: actor, target: target, bow: bow)
            shot.aimsNormally = hold.aimsNormally
            shot.testedAim = hold.aim
            owner.updateBehavior(of: actor.key) { $0.loosedShot() }
            world.raiseCombatEvent(ArcheryGraphNames.attackRelease, on: actor.key)
            if owner.archers.graphShots[actor.key] != nil {
                owner.archers.graphShots[actor.key]?.loosing = shot
            } else {
                world.fireCombatArrow(shot)
            }
        }
    }

    /// From the start of a melee attack to its end the attacker faces the aim, which
    /// the track refreshes on its timer.
    func trackAttack(
        by actor: CombatActorObservation, at target: MeleeTarget,
        attack: (started: Bool, reach: Float), world: any CombatLoopWorld
    ) {
        let reach = attack.reach
        if attack.started {
            owner.swings.attackTracks[actor.key] = CombatAttackTrack(
                target: target.key,
                aim: target.feet
            )
        }
        guard
            var track = owner.swings.attackTracks[actor.key], track.target == target.key,
            owner.machines[actor.key]?.phase.isMeleeAttack == true
        else {
            owner.swings.attackTracks[actor.key] = nil
            return
        }
        let aim = track.advance(
            by: CombatLoopRuntime.fixedStepSeconds, targetFeet: target.feet,
            distance: simd_distance(actor.feet, target.feet), reach: reach
        )
        owner.swings.attackTracks[actor.key] = track
        self.aim(actor.key, at: aim, world: world)
    }

    /// A fighter on its way to a weapon does not aim.
    private func aim(_ key: ReferenceKey, at point: SIMD3<Float>, world: any CombatLoopWorld) {
        guard owner.pickups[key]?.run == nil else { return }
        world.turnCombatActor(key, toward: point)
    }

    /// Notes where `target` stands this step; a second actor in the same step reads the
    /// same two points.
    func track(_ target: MeleeTarget) {
        let known = owner.archers.targetTracks[target.key]
        guard known?.step != owner.stepSeconds else { return }
        var track = known ?? TargetTrack(feet: target.feet, step: owner.stepSeconds)
        track.note(
            target.feet,
            step: owner.stepSeconds,
            seconds: CombatLoopRuntime.fixedStepSeconds
        )
        owner.archers.targetTracks[target.key] = track
    }

    /// Hands one movement decision to the mover, which owns the path and the capsule.
    func route(
        _ command: CombatMovementCommand,
        pace: CombatPace?,
        actor: ReferenceKey,
        world: any CombatLoopWorld
    ) {
        let holding = CombatLoopRuntime.AreaHolding(owner: owner)
        let destination = command.destination.flatMap {
            holding.goal($0, of: actor, world: world)
        }
        guard let destination else {
            world.stopCombatMovement(of: actor)
            return
        }
        world.moveCombatActor(actor, to: destination, pace: pace)
    }

    /// An attack that the pick did not choose costs nothing.
    func payHitFrame(of actor: ReferenceKey, world: any CombatLoopWorld) {
        guard let attack = owner.swings.pickedAttacks[actor] else { return }
        world.payCombatHitFrame(attack, rightHand: world.combatWeapon(of: actor), of: actor)
    }

    /// The contact step: test the actor's own target against the swing's cone. A sweep attack
    /// hits every other actor there first. An ethereal target is never hit.
    func resolveContact(
        actor: CombatActorObservation,
        weapon: MeleeWeaponProfile,
        target: MeleeTarget,
        world: any CombatLoopWorld
    ) {
        let reads = CombatLoopRuntime.BehaviorInputReads(owner: owner)
        let blow = CombatNPCBlowLanding.blow(
            by: actor.key, weapon: weapon, attack: owner.swings.pickedAttacks[actor.key]
        )
        var reached: [ReferenceKey] = []
        if world.combatSweeps(blow) {
            reached = reads.sweptActors(
                by: actor, weapon: weapon, besides: target.key, world: world
            )
        }
        if
            !world.combatInfluence(of: target.key).isEthereal,
            reads.reaches(actor: actor, weapon: weapon, target: target, world: world)
        {
            reached.append(target.key)
        }
        if reached.allSatisfy(world.isGhost) {
            ObjectStrikes(strikes: self).strike(actor: actor, weapon: weapon, world: world)
        }
        for struck in reached {
            apply(from: actor, weapon: weapon, to: struck, world: world)
        }
    }

    /// Which hand a swing that starts now uses, and with which weapons. A bow always
    /// shoots with the right hand.
    func swing(
        of key: ReferenceKey, started step: CombatBehaviorStep, right: MeleeWeaponProfile,
        left: MeleeWeaponProfile?
    ) -> NPCSwing {
        let shoots = right.handType.isRanged
        if step.startedAttack, !shoots {
            owner.strikes[key, default: NPCStrikes()].start(
                dual: left != nil && right.handType.isOneHandedMelee, hand: step.attackHand
            )
        }
        let hand = shoots ? .right : owner.strikes[key]?.hand ?? .right
        return NPCSwing(
            hand: hand,
            weapons: hand.weapons(right: right, left: left),
            shoots: shoots
        )
    }

    /// Sends the picked race attack's event to the actor's graph, with a clip when no graph
    /// takes it, and arms its swing spell; or starts a kill move instead. A shot starts the
    /// graph's draw. True when a kill move started.
    func startSwing(
        _ swing: NPCSwing, by actor: CombatActorObservation, at target: MeleeTarget,
        world: any CombatLoopWorld
    ) -> Bool {
        let choice = CombatLoopRuntime.BehaviorInputReads(owner: owner).pickAttack(
            for: swing,
            by: actor,
            at: target,
            world: world
        )
        // A shot draws through the graph's bow states; the reaction clip is a punch.
        if swing.shoots {
            let crossbow = swing.weapons.first?.handType == .crossbow
            let drawing = world.raiseCombatEvent(
                crossbow ? ArcheryGraphNames.crossbowAttackStart : ArcheryGraphNames.bowAttackStart,
                on: actor.key
            )
            owner.archers.graphShots[actor.key] = drawing ? NPCGraphShot() : nil
            return false
        }
        guard choice != .none else {
            owner.cancelAttack(of: actor.key)
            return false
        }
        // The kill move is asked for once, by the idle search of the attack the actor
        // picked; nothing walks it toward a kill.
        if startsKillMove(actor: actor, swing: swing, target: target, world: world) {
            return true
        }
        let attack = choice.attack
        let event = attack?.event ?? (swing.hand == .left
            ? CombatGraphNames.attackStartLeftHand : CombatGraphNames.attackStart)
        if world.raiseCombatEvent(event, on: actor.key) {
            owner.startGraphSwing(of: actor.key)
        } else {
            world.playCombatClip(swing.hand == .left ? .leftAttack : .attack, on: actor.key)
        }
        if let weapon = swing.weapons.first {
            world.applyCombatSwingSpell(
                CombatNPCBlowLanding.blow(by: actor.key, weapon: weapon, attack: attack),
                at: target.key
            )
        }
        return false
    }

    /// A swing whose target is in reach may play a kill move instead.
    private func startsKillMove(
        actor: CombatActorObservation, swing: NPCSwing, target: MeleeTarget,
        world: any CombatLoopWorld
    ) -> Bool {
        guard
            let first = swing.weapons.first,
            CombatLoopRuntime.BehaviorInputReads(owner: owner).reaches(
                actor: actor, weapon: first, target: target, world: world
            )
        else { return false }
        let attack = owner.swings.pickedAttacks[actor.key]
        let damage = swing.weapons.reduce(0) {
            $0 + landing(world).appliedDamage(
                by: actor.key, weapon: $1, on: target.key, attack: attack
            )
        }
        return world.startCombatKillMove(
            by: actor.key, on: target.key, damage: damage,
            action: KillMoveAttempt.action(
                hand: swing.hand, power: attack?.isPowerAttack ?? false
            )
        )
    }

    /// One landed blow and the hit reactions of both sides. A blow on the player also
    /// joins the trace.
    func apply(
        from actor: CombatActorObservation,
        weapon: MeleeWeaponProfile,
        to target: ReferenceKey,
        world: any CombatLoopWorld
    ) {
        let options = owner.scriptedOptions(of: actor.key)
        var landing = landing(world)
        landing.options = options ?? []
        let reaction = landing.land(
            from: (actor.key, actor.feet),
            weapon: (weapon, owner.swings.pickedAttacks[actor.key]),
            to: target, random: &owner.staggerRandom
        )
        defer {
            if let hit = reaction.hit {
                owner.append(hit)
            }
        }
        // Nobody fights here, so the animations alone show the stagger.
        guard options == nil else { return }
        if reaction.staggers, target != world.combatPlayer.key {
            owner.noteStagger(of: target)
        }
        if reaction.recoils {
            owner.startRecoil(of: actor.key, world: world)
        }
    }

    func landing(_ world: any CombatLoopWorld) -> CombatNPCBlowLanding {
        let settings = owner.settings
        var landing = CombatNPCBlowLanding(
            world: world, settings: settings, skillUses: owner.tuning.skillUses,
            staggers: owner.tuning.staggers
        )
        landing.hand = owner.swings.landingHand
        return landing
    }

    /// Radians from where `actor` faces to `point`, in -pi...pi.
    func facingError(
        of actor: CombatActorObservation,
        toward point: SIMD3<Float>
    ) -> Float {
        let turn = owner.facing(from: actor.feet, toward: point, fallback: actor.yaw) - actor
            .yaw
        return atan2f(sinf(turn), cosf(turn))
    }
}

extension CombatLoopRuntime.BehaviorStrikes {
    struct ObjectStrikes {
        let strikes: CombatLoopRuntime.BehaviorStrikes

        /// The ball starts at the actor's eyes and moves flat along its heading. A struck
        /// object takes the blow's damage.
        func strike(
            actor: CombatActorObservation, weapon: MeleeWeaponProfile, world: any CombatLoopWorld
        ) {
            guard !actor.isDead else { return }
            let owner = strikes.owner
            let isBash = owner.machines[actor.key]?.isBashing == true
            let object = world.strikeSurface(SurfaceSwing(
                attacker: actor.key,
                origin: actor.feet + SIMD3(0, 0, actor.capsule.eyeHeight * actor.scale),
                direction: SIMD3(cosf(actor.yaw), sinf(actor.yaw), 0),
                weapon: weapon, isBash: isBash,
                hand: isBash
                    ? NPCLaunchNode.bashHand(of: owner.swings.pickedAttacks[actor.key]?.data)
                    : owner.swings.landingHand
            ))
            guard
                let object, owner.scriptedOptions(of: actor.key)?.contains(.dealsNoDamage) != true
            else { return }
            let damage = strikes.landing(world).appliedDamage(
                by: actor.key, weapon: weapon, on: object,
                attack: owner.swings.pickedAttacks[actor.key]
            )
            world.damageCombatDestructible(object, amount: damage)
        }
    }
}

nonisolated extension MeleeWeaponProfile {
    /// Something that swings or shoots: no bare hand, no staff, and no spell.
    var holdsWeapon: Bool {
        handType != .handToHand && !handType.drawsAsMagic
    }

    /// What `iMagicEquipped` counts: a spell, or a weapon whose enchantment is cast or strikes
    /// (docs/skyrim/animation/actor-state-graph.md#drawn-hands).
    var isReadyToCast: Bool {
        handType == .spell || enchantment.map { $0.castingType != .constantEffect } == true
    }
}
