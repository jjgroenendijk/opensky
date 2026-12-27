// The damage of one weapon hit before armour, term by term in the game's order
// (docs/skyrim/combat/melee-damage.md#the-order-of-the-terms).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyProgressionInterface

extension CombatShared {
    /// The running number of `blow` on `target`.
    struct StrikeDamage {
        let shared: CombatShared
        let blow: CombatBlow
        let target: ReferenceKey

        /// Sets `strike`'s damage and critical hit. Its sneak factor is already set.
        func resolve(into strike: inout WeaponStrike) {
            guard blow.dealsDamage else {
                strike.damage = 0
                return
            }
            let perks = shared.perks
            let attack = perks.attackSubjects(blow, on: target)
            var damage = source * shared.world.referenceScale(of: blow.attacker)
            if blow.launchDamage == nil, blow.kind.isPowerAttack {
                damage = perks.perkValue(
                    damage, at: .modPowerAttackDamage, on: blow.attacker, subjects: attack
                )
            }
            for entryPoint in [PerkEntryPoint.calculateWeaponDamage, .modAttackDamage] {
                damage = perks.perkValue(
                    damage, at: entryPoint, on: blow.attacker, subjects: attack
                )
            }
            damage = perks.perkValue(
                damage, at: .modIncomingDamage, on: target,
                subjects: perks.defenceSubjects(blow, on: target)
            )
            damage *= strike.sneakMultiplier
            strike.isCritical = perks.rollsCritical(blow, on: target)
            if strike.isCritical {
                damage += perks.criticalDamage(of: blow, on: target, running: damage)
            }
            damage *= value(ActorValueIndex.attackDamageMult) ?? 1
            strike.damage = damage.isFinite ? max(0, damage) : 0
        }

        /// The number the hit starts from: the arrow's, the bash's, or the swing's.
        private var source: Float {
            blow.launchDamage ?? (blow.kind.isBash ? bash : swing) * attackMultiplier + added
        }

        /// The weapon after skill, or bare hands, which take neither skill nor tempering.
        private var swing: Float {
            guard !blow.isBareHanded else {
                return value(ActorValueIndex.unarmedDamage) ?? blow.baseDamage
            }
            let weapon = blow.baseDamage * shared.weaponDamage.weaponMult + blow.tempering
            return weapon * shared.strikes.skillMultiplier(of: blow.attacker, with: blow.handType)
        }

        /// The actor value the attack's own multiplier does not scale.
        private var added: Float {
            guard !blow.isBareHanded, !blow.kind.isBash else { return 0 }
            return blow.handType.addedDamageValue.flatMap(value) ?? 0
        }

        /// The shield's base rating, else the weapon's base damage, else 1, by Block.
        private var bash: Float {
            let strikes = shared.strikes
            let rating = strikes.shieldRating(of: blow.attacker)
            let range = rating == nil
                ? shared.powerAttacks.weaponBash : shared.powerAttacks.shieldBash
            let source = rating ?? (blow.isBareHanded ? 1 : blow.baseDamage)
            return shared.perks.perkValue(
                source * range.factor(
                    blockSkill: strikes.combatBlockSkill(of: blow.attacker),
                    isPlayer: blow.attacker == .player
                ),
                at: .modBashingDamage, on: blow.attacker,
                subjects: PerkEvaluationSubjects(owner: blow.attacker, target: target)
            )
        }

        private var attackMultiplier: Float {
            shared.world.attackData(
                of: blow.attacker, event: blow.attackEvent ?? blow.kind.attackEvent
            )?.damageMultiplier ?? 1
        }

        private func value(_ index: Int32) -> Float? {
            shared.world.actorValues(of: blow.attacker)?(index)
        }
    }
}
