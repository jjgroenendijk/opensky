// Which weapons a race's combat AI may hold, and whether it holds two
// (docs/skyrim/combat/equipment.md).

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
    /// The hands the race's `UNES` slot takes. Nil when it does not pass `QNAM`: the combat AI
    /// then has no unarmed option.
    public let unarmed: EquipSlotHandChoice?
    /// `QNAM` lists the left hand slot before the right one. The hands' attack loops run in
    /// that order (docs/skyrim/combat/blocking.md#loops-that-run-together).
    public let leftHandFirst: Bool
    /// Race flag `0x40000000`: a staff for the right hand goes in either hand.
    public var staffsInEitherHand = false
    /// `QNAM` lists the slots of the voice and of potions.
    public var hasVoice = true
    public var hasPotionSlot = true

    public init(
        equipmentTypes: UInt32?, hands: HandSlots?, dualWields: Bool,
        unarmed: EquipSlotHandChoice? = .fixed([.rightHand, .leftHand]), leftHandFirst: Bool = false
    ) {
        self.equipmentTypes = equipmentTypes
        self.hands = hands
        self.dualWields = dualWields
        self.unarmed = unarmed
        self.leftHandFirst = leftHandFirst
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
            dualWields: race.flags.contains(.canDualWield) && styleAllows,
            unarmed: Self.unarmedHands(
                race.details.unarmedEquipSlot, listed: race.details.equipSlots, slots: slots
            ),
            leftHandFirst: Self.listsLeftFirst(qnam, slots: slots)
        )
        staffsInEitherHand = race.flags.contains(.canDualWield)
        let names = qnam.compactMap { slots.slots[$0.rawValue]?.editorID?.lowercased() }
        hasVoice = qnam.isEmpty || names.contains("voice")
        hasPotionSlot = qnam.isEmpty || names.contains("potion")
    }

    /// The hands a slot of `choice` may take on this race, or nil when it does not pass.
    public func allowed(_ choice: EquipSlotHandChoice) -> EquipSlotHandChoice? {
        guard let hands else { return choice }
        switch choice {
        case let .fixed(wanted):
            return wanted.isSubset(of: hands) ? choice : nil
        case let .choice(wanted):
            let open = wanted.intersection(hands)
            return open.isEmpty ? nil : .choice(open)
        }
    }

    static func listsLeftFirst(_ listed: [FormID], slots: EquipSlotTable) -> Bool {
        let single = listed.lazy.compactMap { slots.slots[$0.rawValue] }
            .map { EquipSlotHands.hands(of: $0) { slots.slots[$0.rawValue] } }
        return single.first { $0 == .leftHand || $0 == .rightHand } == .leftHand
    }

    /// The hands of the unarmed slot, when it passes the race's own slots.
    static func unarmedHands(
        _ unarmed: FormID?, listed: [FormID], slots: EquipSlotTable
    ) -> EquipSlotHandChoice? {
        guard
            let unarmed, unarmedSlotPasses(unarmed, listed: listed, slots: slots),
            let slot = slots.slots[unarmed.rawValue]
        else { return nil }
        return EquipSlotHands.choice(of: slot) { slots.slots[$0.rawValue] }
    }

    /// A slot with no parents passes when `QNAM` lists it; one with parents passes through
    /// them, all of them with "use all parents", else any one.
    public static func unarmedSlotPasses(
        _ unarmed: FormID?, listed: [FormID], slots: EquipSlotTable
    ) -> Bool {
        guard let unarmed else { return false }
        return passes(unarmed, listed: Set(listed), slots: slots, depth: 0)
    }

    private static func passes(
        _ id: FormID, listed: Set<FormID>, slots: EquipSlotTable, depth: Int
    ) -> Bool {
        guard depth < EquipSlotHands.parentDepthCap else { return false }
        guard let slot = slots.slots[id.rawValue], !slot.parents.isEmpty else {
            return listed.contains(id)
        }
        let results = slot.parents.map {
            passes($0, listed: listed, slots: slots, depth: depth + 1)
        }
        return slot.usesAllParents ? !results.contains(false) : results.contains(true)
    }

    /// The `VNAM` bit of a weapon's animation type: hand-to-hand 0, the melee types 1 to 6,
    /// bow 7, staff 8, crossbow 12.
    public static func equipmentBit(of type: Weapon.AnimationType) -> UInt32 {
        type == .crossbow ? 12 : UInt32(type.rawValue)
    }

    /// Whether the combat AI may list `item` as a weapon.
    public func allows(_ item: EquippableItem) -> Bool {
        !item.isWeapon || allows(type: item.animationType, hands: item.occupancy.hands)
    }

    /// Whether the race allows a weapon of `type` that takes `occupied`.
    public func allows(type: Weapon.AnimationType?, hands occupied: HandSlots) -> Bool {
        if
            let equipmentTypes, let type,
            equipmentTypes & (1 << Self.equipmentBit(of: type)) == 0
        {
            return false
        }
        return hands.map(occupied.isSubset) ?? true
    }

    /// `VNAM` bits 1 to 6, the melee weapon types.
    private static let meleeTypes: UInt32 = 0x7E

    /// Whether the race may hold any melee weapon.
    public var allowsMelee: Bool {
        equipmentTypes.map { $0 & Self.meleeTypes != 0 } ?? true
    }
}
