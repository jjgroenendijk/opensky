// What the fighters of `FakeCombatWorld` carry, and the sets they are told to hold.

public import OpenSkyCombat
import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension FakeCombatWorld {
    public var carriedWeapons: [ReferenceKey: [CombatCarriedWeapon]] {
        get { equipment.mapValues(\.weapons) }
        set {
            for (key, weapons) in newValue {
                equipment[key, default: CombatEquipmentFacts()].weapons = weapons
            }
        }
    }

    public func combatEquipment(of key: ReferenceKey) -> CombatEquipmentFacts {
        equipment[key] ?? CombatEquipmentFacts()
    }

    /// Any other action is the power attack.
    public func combatActionEvent(_ name: String, of actor: ReferenceKey) -> String? {
        switch name {
        case "ActionForceEquip": Self.equipChangeEvent
        case CombatGraphNames.drawAction: drawEvents[actor] ?? CombatGraphNames.weapEquip
        case CombatGraphNames.sheatheAction: CombatGraphNames.unequip
        default: genericPowerAttack
        }
    }

    public static let equipChangeEvent = "WeapOutRightReplaceForceEquip"

    public func holdCombatSet(_ set: CombatHeldSet, on key: ReferenceKey) -> Bool {
        heldSets.append(set)
        guard !refusesHeldSets else { return false }
        magic.hold(set, on: key)
        guard var facts = equipment[key] else { return true }
        for index in facts.weapons.indices {
            let item = facts.weapons[index].item
            var hands: CombatEquipmentSlots = []
            if set.right == item {
                hands.insert(.rightHand)
            }
            if set.left == item {
                hands.insert(.leftHand)
            }
            facts.weapons[index].heldIn = hands
        }
        facts.shields = facts.shields.map {
            CombatCarriedShield(
                item: $0.item, armourRating: $0.armourRating, isEquipped: $0.item == set.left
            )
        }
        equipment[key] = facts
        weapons[key] = facts.weapons.first { $0.item == set.right }?.profile
        if let item = set.right {
            weaponEquips.append((key, item))
        }
        return true
    }
}
