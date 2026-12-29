// Worn weapons and shields with real hand conflicts: what fills a hand takes the old thing off.

@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface

@MainActor
final class HandGear: EquipmentAccess {
    /// The hands each item takes, and the ones that only a shield has.
    var hands: [FormID: HandSlots] = [:]
    var shields: Set<FormID> = []
    private(set) var left: FormID?
    private(set) var right: FormID?

    func equipped(on _: InventoryHolder) -> [FormID] {
        Set([left, right].compactMap(\.self)).sorted { $0.rawValue < $1.rawValue }
    }

    func occupancy(of item: FormID) -> EquipmentOccupancy {
        EquipmentOccupancy(
            slots: shields.contains(item) ? .shield : [], hands: hands[item] ?? []
        )
    }

    func equip(_ item: FormID, on holder: InventoryHolder) throws -> EquipmentChange {
        try equip(item, on: holder, hand: occupancy(of: item).hands)
    }

    func equip(
        _ item: FormID, on holder: InventoryHolder, hand: HandSlots
    ) throws -> EquipmentChange {
        let own = occupancy(of: item).hands
        let taken = own == .rightHand ? hand : own
        let removed = emptyHands(taken, on: holder)
        if taken.contains(.leftHand) {
            left = item
        }
        if taken.contains(.rightHand) {
            right = item
        }
        return EquipmentChange(unequipped: removed, changed: true)
    }

    func unequip(_ item: FormID, on _: InventoryHolder) -> Bool {
        let wasWorn = left == item || right == item
        left = left == item ? nil : left
        right = right == item ? nil : right
        return wasWorn
    }

    func emptyHands(_ hands: HandSlots, on holder: InventoryHolder) -> [FormID] {
        var removed: [FormID] = []
        for (slot, item) in [(HandSlots.leftHand, left), (.rightHand, right)] {
            guard let item, hands.contains(slot) else { continue }
            if self.hands[item] == .bothHands || left != right {
                _ = unequip(item, on: holder)
            } else if slot == .leftHand {
                left = nil
            } else {
                right = nil
            }
            removed.append(item)
        }
        return removed
    }

    func heldHands(on _: InventoryHolder) -> HandSlots {
        var held = HandSlots()
        if left != nil {
            held.insert(.leftHand)
        }
        if right != nil {
            held.insert(.rightHand)
        }
        return held
    }

    func leftHand(on _: InventoryHolder) -> LeftHandHold? {
        guard let left, hands[left] == .rightHand else { return nil }
        return LeftHandHold(item: left, paired: left == right)
    }
}
