// The perk entry points of a weapon hit: damage, critical hits, stagger, sweeps,
// arrow deflection, and the spells a hit or a swing applies. The subjects each
// condition tab names, and the sources: docs/skyrim/progression/perks.md.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

/// The perk entry points of combat, and the rolls they make.
final class CombatPerkTerms {
    let world: any CombatWorld
    let items: ItemDefinitionStore?
    let staggers: StaggerSettings
    /// The critical-hit, arrow-deflect, knock, and reflect rolls.
    var random = ConditionRandom()
    /// `fCombatUnarmedCritDamageMult`: an unarmed critical's share of the running damage.
    var unarmedCriticalMult: Float = 1
    /// The player's crouch last frame, so a sneak entry casts its perk spell once.
    var wasPlayerSneaking = false
    /// The graph flags the player's perks set true last frame.
    var perkGraphFlags: Set<String> = []

    init(world: any CombatWorld, items: ItemDefinitionStore?, staggers: StaggerSettings) {
        self.world = world
        self.items = items
        self.staggers = staggers
    }

    /// `key`'s perks at `entryPoint` applied to `value`. Without a world, `value`.
    func perkValue(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        subjects: PerkEvaluationSubjects
    ) -> Float {
        world.perks.perkModified(
            value, at: entryPoint, on: key, subjects: subjects, seams: ConditionContext()
        )
    }

    /// The attacker owns the perk; the weapon and the target are bound.
    func attackSubjects(_ blow: CombatBlow, on target: ReferenceKey) -> PerkEvaluationSubjects {
        PerkEvaluationSubjects(owner: blow.attacker, target: target)
            .binding(.weapon, to: weaponSubject(of: blow))
    }

    /// The weapon a perk tests. Bare hands count as the `Unarmed` record, and a bash has none.
    private func weaponSubject(of blow: CombatBlow) -> ConditionFormSubject? {
        guard !blow.kind.isBash else { return nil }
        return items?.conditionSubject(
            of: blow.isBareHanded ? MeleeImpactChoice.defaultUnarmedWeapon : blow.weapon
        )
    }

    /// The attacker's perks on the damage `hit` deals to one limb.
    func limbDamage(
        _ damage: Float, of hit: CombatHitRecord, by attacker: ReferenceKey, on target: ReferenceKey
    ) -> Float {
        perkValue(
            damage, at: .adjustLimbDamage, on: attacker,
            subjects: PerkEvaluationSubjects(owner: attacker, target: target)
                .binding(.weapon, to: items?.conditionSubject(of: hit.weapon))
        )
    }

    /// The struck actor owns the perk; the attacker and its weapon are bound.
    func defenceSubjects(_ blow: CombatBlow, on target: ReferenceKey) -> PerkEvaluationSubjects {
        PerkEvaluationSubjects(owner: target, attacker: blow.attacker)
            .binding(.attackerWeapon, to: weaponSubject(of: blow))
    }

    /// The attacker's and the target's stagger perks, for a swing, a bash, or an arrow.
    func staggerMultiplier(from attacker: ReferenceKey, on target: ReferenceKey) -> Float {
        perkValue(
            1, at: .modTargetStagger, on: attacker,
            subjects: PerkEvaluationSubjects(owner: attacker, target: target)
        ) * perkValue(
            1, at: .modIncomingStagger, on: target,
            subjects: PerkEvaluationSubjects(owner: target, attacker: attacker)
        )
    }

    /// Whether `blow` is a critical hit, rolled in steps of 0.1 percent
    /// (docs/skyrim/combat/melee-damage.md#critical-hits).
    func rollsCritical(_ blow: CombatBlow, on target: ReferenceKey) -> Bool {
        let swingsWeapon = !blow.isBareHanded && !blow.kind.isBash
        let base = ActorValueIdentity.index(named: "Critical Chance")
            .flatMap { world.actorValues(of: blow.attacker)?($0) } ?? 0
        let weapon = swingsWeapon ? criticalData(of: blow)?.percentMultiplier ?? 1 : 1
        let condition: Float = swingsWeapon && blow.launchDamage == nil ? 0.2 : 1
        let chance = perkValue(
            perkValue(
                base * weapon * condition, at: .calculateCriticalChance, on: blow.attacker,
                subjects: attackSubjects(blow, on: target)
            ),
            at: .modEnemyCriticalChance, on: target,
            subjects: PerkEvaluationSubjects(owner: target, target: blow.attacker)
                .binding(.weapon, to: weaponSubject(of: blow))
        )
        guard chance > 0 else { return false }
        return (random.unit() * 1000).rounded(.down) / 10 < chance
    }

    /// What a critical hit adds to the `running` damage. A bash adds nothing.
    func criticalDamage(
        of blow: CombatBlow, on target: ReferenceKey, running: Float
    ) -> Float {
        guard !blow.kind.isBash else { return 0 }
        return perkValue(
            blow.isBareHanded
                ? unarmedCriticalMult * running : Float(criticalData(of: blow)?.damage ?? 0),
            at: .calculateCriticalDamage, on: blow.attacker,
            subjects: attackSubjects(blow, on: target)
        )
    }

    private func criticalData(of blow: CombatBlow) -> Weapon.CriticalData? {
        blow.weapon.flatMap { items?.weapon($0)?.criticalData }
    }

    /// The spell of the attacker's first passing `Apply Combat Hit Spell` effect, or
    /// `Apply Bashing Spell` for a bash, lands on the target. An unarmed hit is not a
    /// combat hit (CK wiki "Perk Entry Point").
    @discardableResult
    func applyPerkHitSpell(_ blow: CombatBlow, on target: ReferenceKey) -> SpellHitReport? {
        let entryPoint: PerkEntryPoint
        let subjects: PerkEvaluationSubjects
        if blow.kind.isBash {
            entryPoint = .applyBashingSpell
            subjects = PerkEvaluationSubjects(owner: blow.attacker, target: target)
        } else {
            guard blow.weapon != nil else { return nil }
            entryPoint = .applyCombatHitSpell
            subjects = attackSubjects(blow, on: target)
        }
        let disarmChance = blow.kind.isBash
            ? staggers.blockDisarmChance : staggers.attackDisarmChance
        return applyChosenSpell(
            at: entryPoint, perk: (blow.attacker, subjects), caster: blow.attacker,
            on: target, disarmChance: disarmChance
        )
    }

    /// `Apply Weapon Swing Spell`: an enemy's swing at `target` lands the spell of
    /// `target`'s own perk on `target`, before the swing makes contact.
    @discardableResult
    func applyPerkSwingSpell(
        _ blow: CombatBlow,
        at target: ReferenceKey
    ) -> SpellHitReport? {
        applyChosenSpell(
            at: .applyWeaponSwingSpell,
            perk: (target, defenceSubjects(blow, on: target)),
            caster: target,
            on: target
        )
    }

    /// `Apply Sneaking Spell`: entering sneak casts the chosen spell on the player,
    /// as Shadow Warrior's invisibility in combat.
    @discardableResult
    func notePlayerSneaking(_ isSneaking: Bool) -> SpellHitReport? {
        defer { wasPlayerSneaking = isSneaking }
        guard isSneaking, !wasPlayerSneaking else { return nil }
        return applyChosenSpell(
            at: .applySneakingSpell,
            perk: (.player, PerkEvaluationSubjects(owner: .player)),
            caster: .player,
            on: .player
        )
    }

    /// `Set Boolean Graph Variable`: the player's graph flags that changed since the
    /// last frame. A perk that stops passing, as Ranger when sneaking, clears its flag.
    func perkGraphFlagChanges() -> [String: Bool] {
        let now = Set(world.perks.perkChoices(
            at: .setBooleanGraphVariable,
            on: .player,
            subjects: PerkEvaluationSubjects(owner: .player),
            seams: ConditionContext()
        ).compactMap(\.inlineText))
        defer { perkGraphFlags = now }
        var changes: [String: Bool] = [:]
        for name in now.subtracting(perkGraphFlags) {
            changes[name] = true
        }
        for name in perkGraphFlags.subtracting(now) {
            changes[name] = false
        }
        return changes
    }

    /// `Set Sweep Attack`: a swing that sweeps strikes every actor in its arc.
    func perkSweeps(_ blow: CombatBlow) -> Bool {
        perkValue(
            0,
            at: .setSweepAttack,
            on: blow.attacker,
            subjects: PerkEvaluationSubjects(owner: blow.attacker)
                .binding(.weapon, to: items?.conditionSubject(of: blow.weapon))
        ) != 0
    }

    /// `Mod Shield Deflect Arrow Chance`, rolled when an arrow strikes an actor with a
    /// shield. The chance is capped at 100. The vanilla perk's own condition asks for a block.
    func deflectsArrow(_ target: ReferenceKey) -> Bool {
        guard let items else { return false }
        let hasShield = world.gearReads.equippedItems(of: target).contains { worn in
            items.armor[worn.item.rawValue]?.bodyTemplate?.slots.contains(.shield) ?? false
        }
        guard hasShield else { return false }
        let chance = min(100, perkValue(
            0,
            at: .modShieldDeflectArrowChance,
            on: target,
            subjects: PerkEvaluationSubjects(owner: target)
        ))
        return chance > 0 && Float(random.percent()) < chance
    }

    private func applyChosenSpell(
        at entryPoint: PerkEntryPoint,
        perk: (owner: ReferenceKey, subjects: PerkEvaluationSubjects),
        caster: ReferenceKey,
        on target: ReferenceKey,
        disarmChance: Int = 100
    ) -> SpellHitReport? {
        let (owner, subjects) = perk
        guard
            let spell = world.perks.perkChoices(
                at: entryPoint, on: owner, subjects: subjects, seams: ConditionContext()
            ).lazy.compactMap(\.spell).first
        else { return nil }
        // `iPerkAttackDisarmChance` and `iPerkBlockDisarmChance` gate a disarm spell.
        let disarms = spell.effects.contains { $0.effect?.effect.data?.archetype == .disarm }
        if disarms, random.percent() >= disarmChance {
            return nil
        }
        return world.reporter.applySpellHit(SpellHit(
            payload: spell.payload(caster: caster), targets: [SpellHitTarget(key: target)]
        ))
    }

    /// `Mod Power Attack Stamina`, with the swung weapon bound.
    func powerAttackStamina(_ cost: Float, weapon: FormID?, of key: ReferenceKey) -> Float {
        perkValue(
            cost,
            at: .modPowerAttackStamina,
            on: key,
            subjects: PerkEvaluationSubjects(owner: key)
                .binding(.weapon, to: items?.conditionSubject(of: weapon))
        )
    }

    /// `Mod Bow Zoom`: how strong a zoom is; 0 without the perk.
    func bowZoomAmount(bow: FormID?) -> Float {
        perkValue(
            0, at: .modBowZoom, on: .player,
            subjects: PerkEvaluationSubjects(owner: .player)
                .binding(.weapon, to: items?.conditionSubject(of: bow))
        )
    }

    /// `Mod Falling Damage` of `actor` applied to `damage`.
    func fallingDamage(_ damage: Float, on actor: ReferenceKey) -> Float {
        perkValue(
            damage, at: .modFallingDamage, on: actor,
            subjects: PerkEvaluationSubjects(owner: actor)
        )
    }

    /// Hunter's Discipline doubles the chance through this entry point.
    func arrowRecoveryMultiplier(of shooter: ReferenceKey) -> Float {
        world.perks.perkMultiplier(at: .modRecoverArrowChance, on: shooter)
    }

    /// The blocked share after the blocker's `Mod Percent Blocked`, the fortify effects
    /// included: the game's boost perks hold them.
    func blockedShare(_ share: Float, of blocker: ReferenceKey) -> Float {
        perkValue(
            share, at: .modPercentBlocked, on: blocker,
            subjects: PerkEvaluationSubjects(owner: blocker)
        )
    }
}
