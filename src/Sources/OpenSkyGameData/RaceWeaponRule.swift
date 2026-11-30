// Which weapons a race's combat AI may hold, and whether it holds two
// (docs/engine/combat-equipment.md).

public import OpenSkyFormatsESM

/// The race's `VNAM` weapon types, the hands of its `QNAM` slots, and dual wielding.
nonisolated public struct RaceWeaponRule: Equatable, Sendable {
    /// Every type and hand, one weapon: what an actor with no race read gets.
    public static let any = RaceWeaponRule(equipmentTypes: nil, hands: nil, dualWields: false)

    /// `VNAM`; nil allows every type.
    public let equipmentTypes: UInt32?
    /// The hands the race's `QNAM` slots give; nil allows both.
    public let hands: HandSlots?
    /// Race flag `0x40000000` and combat style flag `0x04`.
    public let dualWields: Bool

    public init(equipmentTypes: UInt32?, hands: HandSlots?, dualWields: Bool) {
        self.equipmentTypes = equipmentTypes
        self.hands = hands
        self.dualWields = dualWields
    }

    /// The style flag that lets a dual-wield race put a melee weapon in either hand.
    public static let styleDualWieldFlag: UInt32 = 0x04

    public init(race: Race, style: CombatStyle?, slots: EquipSlotTable) {
        let qnam = race.details.equipSlots
        let hands: HandSlots? = qnam.isEmpty ? nil : qnam.reduce(into: HandSlots()) { hands, id in
            guard let slot = slots.slots[id.rawValue] else { return }
            hands.formUnion(EquipSlotHands.hands(of: slot) { slots.slots[$0.rawValue] })
        }
        let styleAllows = (style?.flags ?? 0) & Self.styleDualWieldFlag != 0
        self.init(
            equipmentTypes: race.details.equipmentFlags, hands: hands,
            dualWields: race.flags.contains(.canDualWield) && styleAllows
        )
    }

    /// The `VNAM` bit of a weapon's animation type: hand-to-hand 0, the melee types 1 to 6,
    /// bow 7, staff 8, crossbow 12.
    public static func equipmentBit(of type: Weapon.AnimationType) -> UInt32 {
        type == .crossbow ? 12 : UInt32(type.rawValue)
    }

    /// Whether the combat AI may list `item` as a weapon.
    public func allows(_ item: EquippableItem) -> Bool {
        guard item.isWeapon else { return true }
        if
            let equipmentTypes, let type = item.animationType,
            equipmentTypes & (1 << Self.equipmentBit(of: type)) == 0
        {
            return false
        }
        if let hands, !item.occupancy.hands.isSubset(of: hands) {
            return false
        }
        return true
    }
}
