// The equipment and keyword facts of the inventory condition seam.
// See docs/skyrim/scripting/condition-functions-world.md#equipment.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface

extension InventoryCoordinator.ItemConditions {
    /// Weapons, shield, and every equipped item of `key`. The hand types stay 0: the
    /// caller knows the graph's hand-type mapping and the readied spells. Nil without
    /// a holder.
    public func conditionEquipment(of key: ReferenceKey) -> ActorEquipmentFacts? {
        guard
            let equipment = coordinator.equipment, let runtime = coordinator.runtime,
            let holder = coordinator.scriptItems.scriptHolder(key) else { return nil }
        let items = runtime.inventory.baselines.items
        func weapon(leftHand: Bool) -> EquippedWeaponFacts? {
            guard case let item?? = coordinator.scriptItems.scriptEquippedWeapon(
                on: key,
                leftHand: leftHand
            ) else {
                return nil
            }
            let record = items.weapon(item)
            var facts = EquippedWeaponFacts(
                item: item, animationType: record?.animationType, skill: record?.skill
            )
            facts.isBound = record?.moreFlags.contains(.boundWeapon) == true
            return facts
        }
        let equipped = equipment.equipped(on: holder).map { item in
            let definition = items.definition(item)
            return EquippedItemFacts(
                keywords: definition?.keywords ?? [],
                isApparel: definition?.family == .armor,
                value: definition?.value ?? 0
            )
        }
        let inLeftHand = equipment.equipped(on: holder).filter {
            equipment.occupancy(of: $0).hands.contains(.leftHand) && items.weapon($0) == nil
        }
        let holdsLeftArmor = inLeftHand.contains { items.definition($0)?.family == .armor }
        return ActorEquipmentFacts(
            rightWeapon: weapon(leftHand: false),
            leftWeapon: weapon(leftHand: true),
            hasShield: holdsLeftArmor
                || coordinator.scriptItems.scriptEquippedShield(on: key).flatMap(\.self) != nil,
            hasTorch: inLeftHand.contains { items.definition($0)?.family == .light },
            items: equipped
        )
    }

    /// The equipped carried light, such as a torch. Nil without one or without a holder.
    public func heldLight(of key: ReferenceKey) -> FormID? {
        guard
            let equipment = coordinator.equipment, let runtime = coordinator.runtime,
            let holder = coordinator.scriptItems.scriptHolder(key) else { return nil }
        let items = runtime.inventory.baselines.items
        return equipment.equipped(on: holder).first { items.definition($0)?.family == .light }
    }

    /// `GetEquipped`: whether `key` wears `item`, loaded or not. A weapon only in the left
    /// hand does not count. Nil without a holder.
    public func conditionIsEquipped(_ item: FormID, on key: ReferenceKey) -> Bool? {
        let scripts = coordinator.scriptItems
        guard
            let equipment = coordinator.equipment, let holder = scripts.storedHolder(key)
        else { return nil }
        guard !scripts.isBeforeBody(holder), equipment.isEquipped(item, on: holder) else {
            return false
        }
        let left = equipment.leftHand(on: holder)
        return left?.item != item || left?.paired == true
    }

    /// How many items of each KWDA keyword the holder carries. Nil without a holder.
    public func conditionKeywordCounts(of key: ReferenceKey) -> [FormID: Int32]? {
        guard
            let runtime = coordinator.runtime,
            let holder = coordinator.scriptItems.storedHolder(key) else { return nil }
        let items = runtime.inventory.baselines.items
        var counts: [FormID: Int32] = [:]
        for stack in coordinator.scriptItems.heldStacks(of: holder) {
            for keyword in items.definition(stack.item)?.keywords ?? [] {
                counts[keyword, default: 0] += stack.count
            }
        }
        return counts
    }
}
