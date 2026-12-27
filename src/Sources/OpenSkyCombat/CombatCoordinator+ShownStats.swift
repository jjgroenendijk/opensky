// The damage and armour the item card and the barter bar show: the player's own
// values after skill and perks, from UESP "Skyrim:Weapons" and "Skyrim:Armor".
// See docs/skyrim/items/barter.md#the-item-card.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyProgressionInterface

extension CombatCoordinator {
    /// The damage of a weapon or ammunition for the player holding it, rounded.
    /// See docs/skyrim/ui/item-menu-bar.md#damage.
    public func shownDamage(of item: FormID, temperLevel: Int32) -> Int? {
        ShownStatRules(owner: self).shownDamage(of: item, temperLevel: temperLevel)
    }

    /// `ceiling((base + tempering) × skill factor)`, then the player's
    /// `Mod Armor Rating` perks, for the player wearing `item`.
    public func shownArmourRating(of item: FormID, temperLevel: Int32) -> Float? {
        ShownStatRules(owner: self).shownArmourRating(of: item, temperLevel: temperLevel)
    }

    /// The player's `Damage Resist`, which armour spells such as Oakflesh raise. The bar
    /// adds it to the worn pieces.
    public var shownArmourBonus: Float {
        let bonus = playerValue(named: "Damage Resist")
        return bonus.isFinite ? bonus : 0
    }

    private func playerValue(named name: String) -> Float {
        ShownStatRules(owner: self).playerValue(named: name)
    }
}

extension CombatCoordinator {
    /// Works out the damage and armour rating the menus show.
    struct ShownStatRules {
        let owner: CombatCoordinator

        func shownDamage(of item: FormID, temperLevel: Int32) -> Int? {
            let shared = owner.shared
            guard let (base, handType) = baseDamage(of: item, temperLevel: temperLevel) else {
                return nil
            }
            var damage = base
            let values = shared.world.actorValues(of: .player)
            if
                let index = SkillUseAction.weaponHit(handType).skillIndex,
                let skill = values?(index)
            {
                damage *= WeaponStrikeRules.playerSkillMultiplier(
                    skill: skill, settings: shared.weaponDamage
                )
            }
            damage += handType.addedDamageValue.flatMap { values?($0) } ?? 0
            let subjects = PerkEvaluationSubjects(owner: .player)
                .binding(.weapon, to: shared.items?.conditionSubject(of: item))
            for entryPoint in [PerkEntryPoint.calculateWeaponDamage, .modAttackDamage] {
                damage = shared.perks.perkValue(
                    damage, at: entryPoint, on: .player, subjects: subjects
                )
            }
            damage *= values?(ActorValueIndex.attackDamageMult) ?? 1
            return damage.isFinite ? Int(max(0, damage).rounded()) : nil
        }

        /// Ammunition counts alone, without the bow that shoots it.
        private func baseDamage(
            of item: FormID, temperLevel: Int32
        ) -> (damage: Float, handType: CombatHandType)? {
            let mult = owner.shared.weaponDamage.weaponMult
            if let weapon = owner.shared.items?.weapon(item) {
                let profile = MeleeWeaponProfile(weapon: weapon)
                let tempering = Tempering.bonus(level: temperLevel, isBodyArmor: false)
                return (profile.damage * mult + tempering, profile.handType)
            }
            return owner.shared.items?.ammunition[item.rawValue].map { ($0.damage * mult, .bow) }
        }

        func shownArmourRating(of item: FormID, temperLevel: Int32) -> Float? {
            let shared = owner.shared
            guard
                let armor = shared.items?.armor[item.rawValue],
                let type = armor.bodyTemplate?.armorType
            else { return nil }
            let isBody = armor.bodyTemplate?.slots.contains(.body) ?? false
            let tempered = Float(armor.armorRating & 0xFFFF) / 100
                + Tempering.bonus(level: temperLevel, isBodyArmor: isBody)
            let scaled = WeaponStrikeRules.armorRating(
                pieces: [WornArmorPiece(rating: tempered, type: type)],
                skills: playerArmourSkills(),
                isPlayer: true,
                settings: shared.weaponDamage
            )
            let subjects = PerkEvaluationSubjects(owner: .player)
                .binding(.item, to: shared.items?.conditionSubject(of: item))
            let rating = shared.perks.perkValue(
                scaled.rounded(.up), at: .modArmorRating, on: .player, subjects: subjects
            )
            return rating.isFinite ? max(0, rating) : nil
        }

        func playerArmourSkills() -> ArmorSkills {
            ArmorSkills(
                light: owner.playerValue(named: "Light Armor"),
                heavy: owner.playerValue(named: "Heavy Armor")
            )
        }

        func playerValue(named name: String) -> Float {
            let shared = owner.shared
            let values = shared.world.actorValues(of: .player)
            return ActorValueIdentity.index(named: name).flatMap { values?($0) } ?? 0
        }
    }
}

nonisolated extension CombatHandType {
    /// The actor value whose points a weapon of this kind adds; nil for a bow, a crossbow,
    /// a staff, or a spell.
    var addedDamageValue: Int32? {
        switch self {
        case .handToHand: ActorValueIndex.unarmedDamage
        case .sword, .dagger, .axe, .mace, .greatsword, .battleaxe: ActorValueIndex.meleeDamage
        default: nil
        }
    }
}
