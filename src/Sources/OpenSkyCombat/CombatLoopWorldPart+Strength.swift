// What one actor's combat strength is made of: its hand weapons, readied spells, unarmed
// damage, armour, and health (docs/engine/combat-strength.md#one-actors-strength).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyProgressionInterface

extension CombatLoopWorldPart {
    func combatStrengthFacts(of key: ReferenceKey) -> CombatStrengthFacts? {
        StrengthReads(owner: self).facts(of: key)
    }

    func combatPlayerDetects(_ key: ReferenceKey) -> Bool {
        StrengthReads(owner: self).playerDetects(key)
    }

    var combatArmourFactors: (scaling: Float, base: Float) {
        (shared.weaponDamage.armorScalingFactor, shared.weaponDamage.armorBaseFactor)
    }

    struct StrengthReads {
        unowned let owner: CombatLoopWorldPart

        func facts(of key: ReferenceKey) -> CombatStrengthFacts? {
            guard let health = owner.shared.world.health(of: key) else { return nil }
            let reads = ActorReads(owner: owner)
            let weapons = [reads.handWeapon(of: key, \.right), reads.handWeapon(of: key, \.left)]
                .compactMap(\.self).map { weaponFigure($0, of: key) }
            let casting = owner.shared.world.castingFacts(of: key)
            var spells = (casting?.readiedSpells ?? []).map(spellFigure)
            if key != .player, spells.isEmpty, let casting {
                // OpenSky's NPCs ready a spell only to cast it, so the best attack spell
                // they could cast stands in for the one the game keeps in hand.
                let best = casting.spells.filter { $0.isSpell && $0.isHostile && !$0.targetsSelf }
                    .map {
                        spellFigure(CombatReadiedSpell(
                            magnitudeSum: $0.option.magnitudeSum,
                            castSeconds: $0.option.chargeSeconds,
                            isFireAndForget: !$0.option.isConcentration
                        ))
                    }.max()
                spells = best.map { [$0] } ?? []
            }
            let values = owner.shared.world.actorValues(of: key)
            let (pieces, rating) = CombatShared.CombatArmor(shared: owner.shared)
                .wornRating(of: key)
            return CombatStrengthFacts(
                attackFigures: weapons + spells,
                unarmedDamage: values?(ActorValueIndex.unarmedDamage) ?? 0,
                inventoryBest: key == .player ? nil : reads.carriedWeapons(of: key)
                    .map { weaponFigure($0.profile, of: key) }.max(),
                armourRating: rating,
                armourPieces: pieces.count { $0.type != .clothing },
                health: health.current
            )
        }

        /// The player detects an actor it has in line of sight within its view.
        func playerDetects(_ key: ReferenceKey) -> Bool {
            true
        }

        private func weaponFigure(_ weapon: MeleeWeaponProfile, of key: ReferenceKey) -> Float {
            var skill: Float = 1
            if
                key == .player,
                let index = SkillUseAction.weaponHit(weapon.handType).skillIndex,
                let value = owner.shared.world.actorValues(of: .player)?(index)
            {
                skill = WeaponStrikeRules.playerSkillMultiplier(
                    skill: value, settings: owner.shared.weaponDamage
                )
            }
            return CombatStrength.weaponFigure(
                damage: weapon.damage, skillMultiplier: skill, speed: weapon.speed,
                ranged: weapon.handType == .bow || weapon.handType == .crossbow
            )
        }

        private func spellFigure(_ spell: CombatReadiedSpell) -> Float {
            CombatStrength.spellFigure(
                magnitudeSum: spell.magnitudeSum, castSeconds: spell.castSeconds,
                divides: spell.isFireAndForget
            )
        }
    }
}
