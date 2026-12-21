// What the gear routine weighs a teammate's held items by: the armour rating for that
// actor, and the damage factor of its weapon skill.
// See docs/skyrim/items/inventory-equipment.md#what-an-npc-wears.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyProgressionInterface

extension InventoryCoordinator {
    /// Scores what one teammate holds.
    struct TeammateGearScorer {
        let world: any InventoryWorld
        let inventory: InventoryRuntime
        let settings: GearScoreSettings
        let teammate: InventoryHolder

        func heldGear() -> [HeldGear] {
            let own = Set(inventory.baseline(of: teammate).stacks.map(\.item))
            return inventory.inventory(of: teammate).stacks.map(\.item).map { item in
                var gear = HeldGear(item)
                gear.armourScore = armourScore(of: item)
                gear.goldValue = inventory.bestCopyValue(of: item, in: teammate)
                if let skill = inventory.baselines.items.weapon(item)?.skill {
                    gear.skillFactor = settings.damageFactor(skill: value(at: skill))
                }
                gear.isGiven = !own.contains(item)
                return gear
            }
        }

        /// The armour rating for this actor; clothing scores 0. Nil for no armour.
        private func armourScore(of item: FormID) -> Float? {
            let items = inventory.baselines.items
            guard let armour = items.armor[item.rawValue] else { return nil }
            let skillName: String? = switch armour.bodyTemplate?.armorType {
            case .light: "Light Armor"
            case .heavy: "Heavy Armor"
            case .clothing, nil: nil
            }
            guard let skillName, let skill = ActorValueIdentity.index(named: skillName)
            else { return 0 }
            // DNAM holds the rating times 100.
            let tempered = Float(armour.armorRating & 0xFFFF) / 100 + Tempering.bonus(
                level: inventory.temperLevel(of: item, in: teammate),
                isBodyArmor: armour.bodyTemplate?.slots.contains(.body) ?? false
            )
            return world.perkModified(
                tempered * settings.armourFactor(skill: value(at: skill)),
                at: .modArmorRating,
                on: teammate.key,
                subjects: PerkEvaluationSubjects(owner: teammate.key)
                    .binding(.item, to: items.conditionSubject(of: item))
            )
        }

        private func value(at index: Int32) -> Float {
            max(0, world.actorValue(index, of: teammate.key) ?? 0)
        }
    }
}
