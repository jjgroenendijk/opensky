// The skill, sneak-attack, and armour terms of one weapon hit, read from the
// world. The arithmetic lives in `WeaponStrikeRules`; the perk terms are in
// `CombatPerkTerms`.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyProgressionInterface

extension CombatShared {
    /// The terms of one weapon hit on a target, and the block and stamina reads around it.
    struct CombatStrikes {
        let shared: CombatShared

        /// The terms of `blow` on `target`, perks of both sides included.
        func strike(_ blow: CombatBlow, on target: ReferenceKey) -> WeaponStrike {
            var strike = WeaponStrike()
            let attack = shared.perks.attackSubjects(blow, on: target)
            if isSneakAttack(by: blow.attacker, on: target) {
                let family = blow.kind.isBash ? 1 : WeaponStrikeRules.sneakMultiplier(
                    handType: blow.handType, settings: shared.weaponDamage
                )
                strike.sneakMultiplier = shared.perks.perkValue(
                    family, at: .modSneakAttackMult, on: blow.attacker, subjects: attack
                )
            }
            strike.armorFraction = CombatArmor(shared: shared).armorFraction(
                of: target,
                against: blow
            )
            if
                let resist = blow.weapon.flatMap({ shared.items?.weapon($0) })?.resist,
                let value = shared.world.actorValues(of: target)?(resist)
            {
                strike.weaponResistFraction = WeaponStrikeRules.weaponResistFraction(
                    targetValue: value
                )
            }
            strike.staggerMultiplier = shared.perks.staggerMultiplier(
                from: blow.attacker, on: target
            )
            StrikeDamage(shared: shared, blow: blow, target: target).resolve(into: &strike)
            return strike
        }

        /// What the weapon skill of `key` makes of its damage. 1 without a skill.
        func skillMultiplier(of key: ReferenceKey, with handType: CombatHandType) -> Float {
            guard
                let index = SkillUseAction.weaponHit(handType).skillIndex,
                let skill = shared.world.actorValues(of: key)?(index)
            else { return 1 }
            return key == .player
                ? WeaponStrikeRules.playerSkillMultiplier(
                    skill: skill, settings: shared.weaponDamage
                )
                : WeaponStrikeRules.npcSkillMultiplier(skill: skill, settings: shared.weaponDamage)
        }

        /// A sneak attack the player landed: Sneak experience and the HUD notice.
        func reportSneakAttack(_ strike: WeaponStrike, ranged: Bool) {
            guard strike.isSneakAttack else { return }
            let amount = ranged
                ? WeaponDamageSettings.sneakSkillUseRanged : shared.weaponDamage.sneakSkillUseMelee
            _ = shared.world.reporter.reportSkillUse(SkillUseEvent(
                actor: .player,
                action: .sneakAttack,
                amount: amount
            ))
            shared.pendingCommands.append(
                .showNotification(
                    shared.weaponDamage
                        .sneakNotice(multiplier: strike.sneakMultiplier)
                )
            )
        }

        /// The player's critical hit on a living actor: "<sCriticalStrike> <name>", with
        /// its sound.
        func reportCriticalStrike(
            _ strike: WeaponStrike,
            blow: CombatBlow,
            on target: ReferenceKey
        ) {
            guard
                strike.isCritical, blow.attacker == .player, target != .player,
                (shared.world.health(of: target)?.current ?? 0) > 0,
                let name = shared.world.actorName(of: target)
            else { return }
            shared.pendingCommands.append(.showSoundNotification(
                shared.weaponDamage.criticalNotice(target: name),
                sound: WeaponDamageSettings.criticalSound
            ))
        }

        /// The player's hit on another living actor counts its critical and sneak events.
        func countCriticalStats(_ strike: WeaponStrike, blow: CombatBlow, on target: ReferenceKey) {
            guard
                blow.attacker == .player, target != .player,
                (shared.world.health(of: target)?.current ?? 0) > 0
            else { return }
            let stats = CriticalHitStats.stats(
                critical: strike.isCritical, sneakAttack: strike.isSneakAttack,
                handType: blow.handType,
                ownsSneakAttackPerk: shared.world.ownsPerkEntry(
                    at: .modSneakAttackMult,
                    on: .player
                )
            )
            shared.pendingCommands.append(contentsOf: stats.map(CombatCommand.incrementStat))
        }

        /// A blocker without stamina pays nothing.
        func applyBlockStamina(
            _ damage: MeleeDamageResult, stagger: Float, to blocker: ReferenceKey
        ) {
            let stamina = ActorValueIdentity.index(named: "Stamina")
                .flatMap { shared.world.actorValues(of: blocker)?($0) }
            guard damage.wasBlocked, stamina ?? 1 > 0 else { return }
            shared.world.damageStamina(
                by: shared.stamina.blockCost(
                    blockedDamage: damage.blockedFraction * damage.incoming, stagger: stagger
                ),
                of: blocker
            )
        }

        /// UESP "Skyrim:Combat": a power attack needs at least one point of stamina.
        func payMeleeStamina(_ cost: Float) -> Bool {
            guard
                let index = ActorValueIdentity.index(named: "Stamina"),
                let stamina = shared.world.actorValues(of: .player)?(index)
            else { return true }
            guard stamina >= 1 else { return false }
            shared.world.damageStamina(by: cost, of: .player)
            return true
        }

        func canPowerBash() -> Bool {
            shared.world.ownsPerk(editorID: "PowerBash", on: .player)
        }

        func combatBlockSkill(of key: ReferenceKey) -> Float {
            ActorValueIdentity.index(named: "Block")
                .flatMap { shared.world.actorValues(of: key)?($0) } ?? MeleeDamage.defaultBlockSkill
        }

        func blocker(_ key: ReferenceKey) -> MeleeBlocker {
            MeleeBlocker(
                skill: combatBlockSkill(of: key),
                shieldPerks: ActorValueIdentity.index(named: "Shield Perks")
                    .flatMap { shared.world.actorValues(of: key)?($0) } ?? 0
            )
        }

        /// The base armour rating of the shield `key` wears, without tempering, or nil
        /// without one.
        func shieldRating(of key: ReferenceKey) -> Float? {
            shieldArmor(of: key).map { Float($0.armorRating & 0xFFFF) / 100 }
        }

        /// The shield `key` wears, or nil without one.
        func shieldArmor(of key: ReferenceKey) -> Armor? {
            shared.world.gearReads.equippedItems(of: key).lazy.compactMap { worn -> Armor? in
                guard
                    let armor = shared.items?.armor[worn.item.rawValue],
                    armor.bodyTemplate?.slots.contains(.shield) ?? false
                else { return nil }
                return armor
            }.first
        }

        /// Only the player sneak attacks: the player has no detection state toward an
        /// NPC. A target already fighting the player knows where the player is.
        func isSneakAttack(by attacker: ReferenceKey, on target: ReferenceKey) -> Bool {
            guard attacker == .player, target != .player else { return false }
            if let loop = shared.loop, loop.activity(of: target) != .notFighting {
                return false
            }
            return !shared.world.awareness(of: target, toward: attacker).isDetected
        }

        /// What `target` blocks a blow of `attacker` with: its guard, when `attacker` stands
        /// in front of it (docs/skyrim/combat/melee-damage.md#what-a-block-needs).
        func meleeBlock(of target: ReferenceKey, from attacker: ReferenceKey) -> MeleeBlockKind? {
            meleeBlock(of: target).flatMap { faces(target, attacker) ? $0 : nil }
        }

        /// What `target` holds up as its guard, whichever way it faces.
        func meleeBlock(of target: ReferenceKey) -> MeleeBlockKind? {
            let isBlocking = target == .player && shared.melee?.state.isBlocking == true
            return CombatCore.block(
                of: target,
                playerIsBlocking: isBlocking,
                playerShieldRating: isBlocking ? shieldRating(of: target) : nil,
                machineBlock: target == .player ? nil : npcBlock(of: target)
            )
        }

        /// An NPC with a shield blocks with it, so the shield formula applies (UESP
        /// "Skyrim:Block").
        func npcBlock(of target: ReferenceKey) -> MeleeBlockKind? {
            guard let kind = shared.loop?.blockKind(of: target) else { return nil }
            return shieldRating(of: target)
                .map { MeleeBlockKind.shield(baseArmorRating: $0) } ?? kind
        }
    }
}

extension CombatShared {
    /// The fraction of a blow a target's worn armour stops.
    struct CombatArmor {
        let shared: CombatShared

        /// The fraction of a blow `target`'s worn armour stops. Each piece passes the
        /// wearer's `Mod Armor Rating`, and the sum the attacker's `Mod Target Damage Resistance`.
        func armorFraction(of target: ReferenceKey, against blow: CombatBlow? = nil) -> Float {
            guard shared.items != nil else { return 0 }
            let (pieces, worn) = wornRating(of: target)
            var rating = worn
            if let blow {
                rating = shared.perks.perkValue(
                    rating,
                    at: .modTargetDamageResistance,
                    on: blow.attacker,
                    subjects: shared.perks.attackSubjects(blow, on: target)
                )
            }
            return WeaponStrikeRules.armorFraction(
                rating: rating,
                pieces: pieces,
                settings: shared.weaponDamage
            )
        }

        /// The worn pieces and the armour rating they and `Damage Resist` give, before the
        /// attacker's perks.
        func wornRating(of target: ReferenceKey) -> (pieces: [WornArmorPiece], rating: Float) {
            guard let items = shared.items else { return ([], 0) }
            let pieces = shared.world.gearReads.equippedItems(of: target)
                .compactMap { worn -> WornArmorPiece? in
                    guard
                        let armor = items.armor[worn.item.rawValue],
                        let type = armor.bodyTemplate?.armorType
                    else { return nil }
                    let isBody = armor.bodyTemplate?.slots.contains(.body) ?? false
                    let tempered = Float(armor.armorRating & 0xFFFF) / 100
                        + Tempering.bonus(level: worn.temperLevel, isBodyArmor: isBody)
                    let rating = shared.perks.perkValue(
                        tempered,
                        at: .modArmorRating,
                        on: target,
                        subjects: PerkEvaluationSubjects(owner: target)
                            .binding(.item, to: items.conditionSubject(of: worn.item))
                    )
                    return WornArmorPiece(rating: rating, type: type)
                }
            let values = shared.world.actorValues(of: target)
            let read = { (name: String) -> Float in
                ActorValueIdentity.index(named: name).flatMap { values?($0) } ?? 0
            }
            let rating = WeaponStrikeRules.armorRating(
                pieces: pieces,
                skills: ArmorSkills(light: read("Light Armor"), heavy: read("Heavy Armor")),
                isPlayer: target == .player,
                extra: read("Damage Resist"),
                settings: shared.weaponDamage
            )
            return (pieces, rating)
        }
    }
}
