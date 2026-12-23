// How a chosen set reaches the two hands of an NPC.

import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import Testing

@MainActor
struct CombatHandChangeTests {
    private final class Hands: EquipmentAccess {
        static let bow = FormID(2)
        private(set) var calls: [String] = []

        func equipped(on _: InventoryHolder) -> [FormID] {
            []
        }

        func occupancy(of item: FormID) -> EquipmentOccupancy {
            EquipmentOccupancy(hands: item == Self.bow ? .bothHands : .rightHand)
        }

        func equip(_ item: FormID, on holder: InventoryHolder) throws -> EquipmentChange {
            try equip(item, on: holder, hand: .rightHand)
        }

        func equip(
            _ item: FormID, on _: InventoryHolder, hand: HandSlots
        ) throws -> EquipmentChange {
            calls.append("\(hand == .leftHand ? "left" : "right") \(item.rawValue)")
            return EquipmentChange(unequipped: [], changed: true)
        }

        func unequip(_: FormID, on _: InventoryHolder) -> Bool {
            false
        }

        func emptyHands(_ hands: HandSlots, on _: InventoryHolder) -> [FormID] {
            calls.append(
                hands == .bothHands ? "empty both"
                    : hands == .leftHand ? "empty left" : "empty right"
            )
            return []
        }

        func heldHands(on _: InventoryHolder) -> HandSlots {
            []
        }

        func leftHand(on _: InventoryHolder) -> LeftHandHold? {
            nil
        }
    }

    @Test(arguments: [
        (CombatHeldSet(), ["empty both"]),
        (CombatHeldSet(right: FormID(1)), ["empty left", "right 1"]),
        (CombatHeldSet(left: FormID(3)), ["empty right", "left 3"]),
        (CombatHeldSet(right: FormID(1), left: FormID(1)), ["right 1", "left 1"]),
        (CombatHeldSet(right: FormID(2), left: FormID(2)), ["right 2"])
    ])
    func eachHandGetsItsItem(_ set: CombatHeldSet, _ calls: [String]) throws {
        let hands = Hands()
        try CombatHandChange(equipment: hands, holder: .player).hold(set)
        #expect(hands.calls == calls)
    }
}
