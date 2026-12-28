// The player's gear in combat: the readied hands, the worn items, the arrow, and the
// bow zoom. Eagle Eye's `Mod Bow Zoom` sets how strong
// it is, its bow `Mod Power Attack Stamina` the drain per second, and Steady Hand's
// `Bow Speed Bonus` the time scale while zoomed. See docs/skyrim/combat/archery.md.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension CombatShared {
    /// The player's hands, worn items, arrows, and bow zoom, read from the world.
    struct CombatGear {
        let shared: CombatShared

        func readiedHands() -> ReadiedHands {
            ReadiedHands(
                right: shared.world.gearReads.hasReadiedSpell(in: .right),
                left: shared.world.gearReads.hasReadiedSpell(in: .left)
            )
        }

        func wornItems() -> [CombatWornItem] {
            guard
                let equipment = shared.world.gearReads.equipment,
                let items = shared.items else { return [] }
            let leftHand = equipment.leftHand(on: .player)
            return equipment.equipped(on: .player).flatMap { item -> [CombatWornItem] in
                guard let weapon = items.weapon(item) else {
                    return [CombatCore.wornItem(
                        equipment.occupancy(of: item),
                        isLight: items.definition(item)?.family == .light
                    )]
                }
                let enchantment = shared.world.gearReads.enchantmentProfile(of: item)
                let profile = MeleeWeaponProfile(weapon: weapon, enchantment: enchantment)
                    .tempered(level: shared.world.gearReads.temperLevel(of: item))
                guard let leftHand, leftHand.item == item else { return [.weapon(profile)] }
                return leftHand
                    .paired ? [.weapon(profile), .leftWeapon(profile)] : [.leftWeapon(profile)]
            }
        }

        /// The first weapon the player has equipped, or nil when unarmed.
        func playerWeapon() -> Weapon? {
            guard
                let equipment = shared.world.gearReads.equipment,
                let items = shared.items else { return nil }
            return equipment.equipped(on: .player).lazy.compactMap { items.weapon($0) }.first
        }

        /// Whether the right hand holds a bow, a crossbow, or a staff.
        var rightHandShoots: Bool {
            guard
                let equipment = shared.world.gearReads.equipment,
                let items = shared.items else { return false }
            let left = equipment.leftHand(on: .player)
            return equipment.equipped(on: .player).contains { item in
                guard let weapon = items.weapon(item) else { return false }
                if let left, left.item == item, !left.paired {
                    return false
                }
                return [.bow, .crossbow, .staff].contains(weapon.animationType)
            }
        }

        func selectedArrow(bolts: Bool = false) -> ArcheryAmmunition? {
            guard let items = shared.items else { return nil }
            return CombatCore.arrow(
                equipped: shared.world.gearReads.equipment?.equipped(on: .player) ?? [],
                carried: shared.world.gearReads.playerCarriedItems(),
                bolts: bolts,
                resolve: items.archeryAmmunition
            )
        }

        func weaponSpeedMultiplier() -> Float {
            ActorValueIdentity.index(named: "Weapon Speed Mult")
                .flatMap { shared.world.actorValues(of: .player)?($0) } ?? 1
        }

        /// What the zoom reads this frame besides the keys.
        func bowZoomConditions(bow: FormID?) -> BowZoomInput {
            let stamina = ActorValueIdentity.index(named: "Stamina")
                .flatMap { shared.world.actorValues(of: .player)?($0) }
            return BowZoomInput(
                amount: shared.perks.bowZoomAmount(bow: bow),
                hasStamina: (stamina ?? 1) >= 1,
                timeIsSlowed: shared.isTimeSlowed
            )
        }

        /// Eagle Eye sets the bow's power attack stamina, and UESP gives the zoom drain as
        /// that much per second. Regeneration stays held while zoomed and for
        /// `fBowZoomStaminaRegenDelay` after.
        func drainBowZoomStamina(bow: FormID?, delta: Float) {
            guard shared.archery?.zoom.isZoomed == true, delta > 0 else { return }
            shared.world.pauseBowZoomStamina()
            let base = shared.archery?.settings.bowZoomStaminaDrain ?? 0
            let perSecond = shared.perks.powerAttackStamina(base, weapon: bow, of: .player)
            guard perSecond > 0, perSecond.isFinite else { return }
            shared.world.damageStamina(by: perSecond * delta, of: .player)
        }

        /// The world's and the player's share of normal speed: `Bow Speed Bonus` while
        /// zoomed, which Steady Hand lowers, else 1.
        var bowZoomTimeScale: Float {
            guard
                shared.archery?.zoom.isZoomed == true,
                let bonus = shared.world.actorValues(of: .player)?(ActorValueIndex.bowSpeedBonus),
                bonus.isFinite, bonus > 0
            else { return 1 }
            return min(bonus, 1)
        }
    }
}
