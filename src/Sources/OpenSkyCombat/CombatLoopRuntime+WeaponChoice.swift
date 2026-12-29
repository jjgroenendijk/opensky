// Each NPC fighter picks what its hands hold for the distance to its target: a sword and a
// shield close in, its bow far out (docs/skyrim/combat/equipment.md).

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.WeaponReadiness {
    /// One fixed step of every fighter's equipment choice. A new set is equipped at once. With
    /// the weapon out, the graph plays the change and nothing is put away.
    func stepWeaponChoices(
        among actors: [ReferenceKey: CombatActorObservation], world: any CombatLoopWorld
    ) {
        for key in owner.weaponChoices.keys
            where owner.targets[key] == nil || actors[key] == nil
        {
            owner.weaponChoices[key] = nil
        }
        let targets = owner.targets
        for key in owner.choiceOrder.sorted(Array(targets.keys)) where key != .player {
            guard
                let targetKey = targets[key],
                let actor = actors[key], !actor.isDead,
                owner.actsInFight(key)
            else {
                owner.weaponChoices[key] = nil
                continue
            }
            guard
                allowsEquip(key, world: world), !world.combatIsInKillMove(key),
                owner.pickups[key]?.isAtItem != true
            else { continue }
            var clock = owner.weaponChoices[key] ?? CombatWeaponClock()
            if
                clock.advance(by: CombatLoopRuntime.fixedStepSeconds),
                let target = target(targetKey, among: actors, world: world)
            {
                choose(for: actor, against: target, clock: &clock, world: world)
            }
            owner.weaponChoices[key] = clock
        }
    }

    /// Works out both sets and starts the change to the one to use now.
    private func choose(
        for actor: CombatActorObservation, against target: ChoiceTarget,
        clock: inout CombatWeaponClock, world: any CombatLoopWorld
    ) {
        var facts = world.combatEquipment(of: actor.key)
        if facts.carriedTorch != nil, !world.combatMagic.isDark(for: actor.key) {
            facts.carriedTorch = nil
        }
        clock.leftHandFirst = facts.leftHandFirst
        let situation = CombatEquipmentSituation(
            distance: simd_distance(actor.feet, target.feet),
            distanceSoon: owner.archers.distanceSoon(
                from: (actor.key, actor.feet), to: (target.key, target.feet)
            ),
            radii: actor.capsule.radius * actor.scale + target.radius,
            targetRange: target.range,
            unreachable: owner.unreachableDistance(of: actor.key, toward: target.key)
        )
        var magic = world.combatMagic.facts(of: actor.key, against: target.key)
        let choice = Choice(
            actor: actor, target: target, facts: facts, situation: situation, world: world
        )
        let entries = entries(for: choice, magic: &magic, clock: &clock)
        let budgets = CombatMagicList.budgets(of: magic)
        let useNow = CombatEquipmentChoice.useNow(entries, situation: situation, budgets: budgets)
        clock.sets = CombatEquipmentSets(
            ideal: CombatEquipmentSetMeasure(
                of: CombatEquipmentChoice.ideal(entries, budgets: budgets), in: entries,
                distanceLimit: 0
            ),
            useNow: CombatEquipmentSetMeasure(
                of: useNow, in: entries, distanceLimit: situation.distanceLimit
            ),
            radii: situation.radii, targetRange: situation.targetRange
        )
        clock.fightsBareHanded = useNow.contains { $0.item == .unarmed }
        select(useNow, from: magic.items, clock: &clock, of: actor.key)
        hold(useNow, magic: magic.items, clock: &clock, for: choice)
    }

    /// The entries of the gear and of the magic items that are of use now.
    private func entries(
        for choice: Choice, magic: inout CombatMagicFacts, clock: inout CombatWeaponClock
    ) -> [CombatEquipmentEntry] {
        let actor = choice.actor
        let style = owner.styleTuning(of: actor.key) ?? .neutral
        let gear = CombatEquipmentList.entries(
            of: choice.facts, style: style, flees: owner.machines[actor.key]?.phase == .fleeing,
            measures: CombatEquipmentMeasures(
                reach: { reach(of: $0, actor: actor) }, shot: { range(of: $0, held: actor) }
            )
        )
        magic.items = magic.items.map { item in
            guard let weapon = item.boundWeapon else { return item }
            var item = item
            item.boundScore = CombatEquipmentList.plainScore(of: weapon, style: style)
            item.boundReach = weapon.isRanged
                ? range(of: weapon, held: actor).maximum : reach(of: weapon.profile, actor: actor)
            return item
        }
        let attacks = gear + CombatMagicList.entries(of: magic, style: style) {
            $0.use.kind == .attack
        }
        clock.bestPlainAttack = attacks.filter { $0.itemClass == .attack }.map(\.score).max() ?? 0
        clock.reachesTarget = attacks.contains {
            $0.itemClass == .attack && CombatEquipmentChoice.strikesPastMark(
                $0,
                in: choice.situation
            )
        }
        clock.bestAttack = attacks.filter { $0.itemClass == .attack }.map { entry in
            var entry = entry
            entry.score = CombatEquipmentChoice.score(of: entry, in: choice.situation)
            return entry
        }.max { $0.score < $1.score }
        guard !magic.items.isEmpty, let caster = choice.world.combatMagic.caster(of: actor.key)
        else { return gear }
        let now = CombatLoopRuntime.SituationReads(
            owner: owner, world: choice.world, actor: actor, target: choice.target.body,
            caster: caster
        ).situation(paidBy: nil, bestAttack: clock.bestAttack)
        return gear + CombatMagicList.entries(of: magic, style: style) { item in
            var now = now
            if item.isStaff, let hand = SpellHand.allCases.first(where: {
                item.heldIn.contains(CombatEquipmentSlots($0))
            }) {
                now.staffCharge = magic.staffCharge[hand] ?? .infinity
            }
            return CombatMagicTest.passes(item, in: now)
        }
    }

    /// The voice and the potion slot. A shout that runs keeps the voice.
    private func select(
        _ chosen: [CombatEquipmentEntry], from items: [CombatMagicItem],
        clock: inout CombatWeaponClock, of key: ReferenceKey
    ) {
        func item(in slot: CombatEquipmentSlots) -> CombatMagicItem? {
            chosen.first { $0.slots == slot }.flatMap { entry in
                items.first { $0.item == entry.item }
            }
        }
        var magic = owner.magics[key] ?? CombatFighterMagic()
        var shout = item(in: .voice)
        if let old = magic.shout, shout?.item != old.item {
            let isHeld = clock.shoutHeld < CombatWeaponClock.spellHoldSeconds
            if isHeld || magic.shoutLoop.isShouting {
                shout = old
            }
        }
        if shout?.item != magic.shout?.item {
            clock.shoutHeld = 0
        }
        magic.select(shout: shout, potion: item(in: .potion))
        owner.magics[key] = magic
    }

    private func hold(
        _ useNow: [CombatEquipmentEntry], magic: [CombatMagicItem],
        clock: inout CombatWeaponClock, for choice: Choice
    ) {
        let (facts, world, key) = (choice.facts, choice.world, choice.actor.key)
        let held = CombatHeldSet(held: facts, magic: magic)
        var free = clock.freeHands
        for (hand, state) in owner.magics[key]?.hands ?? [:] where state.cast.isCasting {
            free.remove(CombatEquipmentSlots(hand))
        }
        var chosen = held.changing(free, to: CombatHeldSet(useNow, over: held, magic: magic))
        clock.bow = facts.weapons.first { $0.isRanged && $0.item == chosen.right }
        if chosen != held {
            // A refused change also starts the hold time, so it is not asked for again at once.
            clock.noteChange(of: chosen.changedHands(from: held)) { slot in
                let hand: SpellHand = slot == .leftHand ? .left : .right
                return CombatWeaponClock.holdSeconds(
                    of: magic.first { chosen.holds($0, in: hand) }?.item
                )
            }
            if world.holdCombatSet(chosen, on: key) {
                showChange(of: key, world: world)
            } else {
                chosen = held
            }
        }
        for hand in owner.magics[key]?.take(magic, holding: chosen) ?? [] {
            world.combatMagic.stop(in: hand, by: key)
        }
    }

    /// Writes the hand types, and plays the change when the weapon is out.
    private func showChange(of key: ReferenceKey, world: any CombatLoopWorld) {
        let graph = CombatLoopRuntime.WeaponReadiness.WeaponDrawGraph()
        let isOut = owner.drawState(of: key)?.isWeaponInHand == true
        let hands = graph.handTypes(of: key, world: world)
        owner.replacedHands[key]?.note(
            left: hands.left ?? .handToHand, right: hands.right, isOut: isOut
        )
        graph.writeHandTypes(of: key, world: world)
        // Force Equip shows a change of what the drawn hands hold.
        guard isOut, let event = world.combatActionEvent("ActionForceEquip", of: key)
        else { return }
        world.raiseCombatEvent(event, on: key)
        owner.replacedHands[key]?.equipChangeSent()
    }

    /// An actor that runs no graph never waits.
    private func allowsEquip(_ key: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        world.combatActorVariable(named: CombatGraphNames.isEquipAllowed, on: key)?.boolValue
            ?? true
    }

    // MARK: - The target

    /// What one look of one fighter reads.
    private struct Choice {
        let actor: CombatActorObservation
        let target: ChoiceTarget
        let facts: CombatEquipmentFacts
        let situation: CombatEquipmentSituation
        let world: any CombatLoopWorld
    }

    private struct ChoiceTarget {
        let body: MeleeTarget
        let radius: Float
        let range: Float

        var key: ReferenceKey {
            body.key
        }

        var feet: SIMD3<Float> {
            body.feet
        }
    }

    private func target(
        _ key: ReferenceKey, among actors: [ReferenceKey: CombatActorObservation],
        world: any CombatLoopWorld
    ) -> ChoiceTarget? {
        let range = targetRange(of: key, world: world) ?? 0
        let player = world.combatPlayer
        if key == player.key {
            return ChoiceTarget(
                body: MeleeTarget(key: key, feet: player.feet, capsule: player.capsule),
                radius: player.capsule.radius * player.scale, range: range
            )
        }
        return actors[key].map {
            ChoiceTarget(
                body: MeleeTarget(key: key, feet: $0.feet, capsule: $0.capsule),
                radius: $0.capsule.radius * $0.scale, range: range
            )
        }
    }

    /// The longest range of what `key` holds: a weapon, a hostile spell, or its bare hands
    /// when it holds nothing else that reaches. Nil without any of them
    /// (docs/skyrim/combat/equipment-movement.md#the-targets-range).
    func targetRange(of key: ReferenceKey, world: any CombatLoopWorld) -> Float? {
        let weapon = world.combatWeapon(of: key)
        let spell = world.combatMagic.heldRange(of: key)
        guard weapon.handType != .staff, weapon.handType != .spell else { return spell }
        if weapon.handType == .handToHand, spell != nil {
            return spell
        }
        let player = world.combatPlayer
        let body = key == player.key ? (player.scale, player.unarmedReach)
            : world.combatActor(key: key).map { ($0.scale, $0.unarmedReach) } ?? (1, nil)
        let reach = longestStrike(weapon, scale: body.0, unarmed: body.1)
        return max(reach, spell ?? 0)
    }

    // MARK: - Ranges

    private func longestStrike(
        _ weapon: MeleeWeaponProfile, scale: Float, unarmed: Float?
    ) -> Float {
        switch weapon.handType {
        case .bow, .crossbow, .staff, .spell: NPCArcheryRange(style: .neutral, radius: 0).longest
        default:
            MeleeSwing.reach(
                weapon: weapon, settings: owner.settings, actorScale: scale, unarmedReach: unarmed
            )
        }
    }

    func reach(of weapon: MeleeWeaponProfile, actor: CombatActorObservation) -> Float {
        longestStrike(weapon, scale: actor.scale, unarmed: actor.unarmedReach)
    }

    /// The distances `actor` can use `weapon` at.
    func range(
        of weapon: CombatCarriedWeapon, held actor: CombatActorObservation
    ) -> CombatEquipmentRange {
        guard weapon.isRanged else {
            return .melee(reach: reach(of: weapon.profile, actor: actor))
        }
        let shot = NPCArcheryRange(
            style: .neutral, radius: 0, ballisticRange: weapon.ballisticRange,
            blastRadius: weapon.blastRadius
        )
        return .ranged(minimum: shot.minimum, maximum: shot.longest)
    }
}
