// A worn set the tests change by hand, with one one-handed sword in the right hand.

@testable public import OpenSkyFormatsESM
@testable public import OpenSkyGameData
public import OpenSkyInventoryInterface

@MainActor
public final class FakeHandEquipment: EquipmentAccess {
    public static let oneHandedSword = FormID(0xA01)

    public var worn: [FormID] = []
    public var left: LeftHandHold?

    public init() {}

    public func equipped(on _: InventoryHolder) -> [FormID] {
        worn
    }

    public func occupancy(of item: FormID) -> EquipmentOccupancy {
        item == Self.oneHandedSword ? EquipmentOccupancy(hands: .rightHand) : .none
    }

    public func equip(_ item: FormID, on _: InventoryHolder) throws -> EquipmentChange {
        worn.append(item)
        return EquipmentChange(unequipped: [], changed: true)
    }

    public func equip(
        _ item: FormID, on holder: InventoryHolder, hand _: HandSlots
    ) throws -> EquipmentChange {
        try equip(item, on: holder)
    }

    public func unequip(_ item: FormID, on _: InventoryHolder) -> Bool {
        let before = worn.count
        worn.removeAll { $0 == item }
        return worn.count != before
    }

    public func emptyHands(_ hands: HandSlots, on _: InventoryHolder) -> [FormID] {
        let doomed = worn.filter { occupancy(of: $0).hands.overlaps(hands) }
        worn.removeAll { doomed.contains($0) }
        return doomed
    }

    public func heldHands(on _: InventoryHolder) -> HandSlots {
        worn.reduce(into: HandSlots()) { $0.formUnion(occupancy(of: $1).hands) }
    }

    public func leftHand(on _: InventoryHolder) -> LeftHandHold? {
        left
    }
}
