// What an actor holds and wears, as the equipment condition functions read it.
// See docs/skyrim/scripting/condition-functions-world.md#equipment.

import Foundation
public import OpenSkyFormatsESM

/// The weapon in one hand.
nonisolated public struct EquippedWeaponFacts: Equatable, Sendable {
    public var item: FormID
    /// The WEAP DNAM animation type, nil for hand-to-hand.
    public var animationType: Weapon.AnimationType?
    /// The DNAM skill as an actor-value index, nil when the record names none.
    public var skill: Int32?
    /// The WEAP flags-2 bound weapon bit.
    public var isBound = false

    public init(item: FormID, animationType: Weapon.AnimationType?, skill: Int32?) {
        self.item = item
        self.animationType = animationType
        self.skill = skill
    }
}

/// One worn or held item.
nonisolated public struct EquippedItemFacts: Equatable, Sendable {
    /// KWDA, raw FormIDs as the item's plugin spells them.
    public var keywords: [FormID]
    /// An ARMO record: armour or clothing.
    public var isApparel: Bool
    public var value: Int32

    public init(keywords: [FormID], isApparel: Bool, value: Int32) {
        self.keywords = keywords
        self.isApparel = isApparel
        self.value = value
    }
}

nonisolated public struct ActorEquipmentFacts: Equatable, Sendable {
    /// `GetEquippedItemType` codes per hand, the behaviour graph's hand types.
    public var leftHandType: Int32
    public var rightHandType: Int32
    public var rightWeapon: EquippedWeaponFacts?
    public var leftWeapon: EquippedWeaponFacts?
    /// Any `ARMO` in the left hand, not only one on the shield slot.
    public var hasShield: Bool
    /// A carried `LIGH` in the left hand.
    public var hasTorch: Bool
    public var items: [EquippedItemFacts]

    public init(
        leftHandType: Int32 = 0,
        rightHandType: Int32 = 0,
        rightWeapon: EquippedWeaponFacts? = nil,
        leftWeapon: EquippedWeaponFacts? = nil,
        hasShield: Bool = false,
        hasTorch: Bool = false,
        items: [EquippedItemFacts] = []
    ) {
        self.leftHandType = leftHandType
        self.rightHandType = rightHandType
        self.rightWeapon = rightWeapon
        self.leftWeapon = leftWeapon
        self.hasShield = hasShield
        self.hasTorch = hasTorch
        self.items = items
    }

    /// `GetEquippedItemType` for a casting-source parameter: 0 left, 1 right. The voice
    /// and instant sources hold no item.
    func itemType(source: Int32) -> Int32 {
        switch source {
        case 0: leftHandType
        case 1: rightHandType
        default: 0
        }
    }

    /// `HasBoundWeaponEquipped`: parameter 0 asks about the left hand, 1 the right.
    func holdsBoundWeapon(hand: Int32) -> Bool {
        switch hand {
        case 0: leftWeapon?.isBound == true
        case 1: rightWeapon?.isBound == true
        default: false
        }
    }

    func apparel(with keyword: FormID) -> Int {
        items.count { $0.isApparel && $0.keywords.contains(keyword) }
    }
}
