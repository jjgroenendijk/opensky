// What an equippable item occupies: biped slots for worn armor (`BodySlots`,
// from BOD2/BODT) and hands for a weapon or shield. A conflict is an overlap in either.
// Hands come from the weapon's ETYP link through EQUP (`EquipSlotTable`), not
// from the animation type. See docs/skyrim/formats/shouts-equip-slots.md,
// docs/skyrim/items/inventory-equipment.md, and docs/skyrim/items/inventory-state.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The hands an equipped item takes. Not a biped slot: nothing in BOD2/BODT
/// describes holding something.
nonisolated public struct HandSlots: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let rightHand = HandSlots(rawValue: 1 << 0)
    public static let leftHand = HandSlots(rawValue: 1 << 1)
    public static let bothHands: HandSlots = [.rightHand, .leftHand]

    /// True when the two sets share at least one hand.
    public func overlaps(_ other: HandSlots) -> Bool {
        !isDisjoint(with: other)
    }
}

/// Everything one equipped item takes up, across the three kinds of slot.
nonisolated public struct EquipmentOccupancy: Equatable, Sendable {
    public let slots: BodySlots
    public let hands: HandSlots
    /// The one ammunition slot: arrows or bolts, worn in the quiver.
    public let ammunition: Bool

    /// Takes nothing — the reading for an item that is carryable but not
    /// wearable, such as a potion.
    public static let none = EquipmentOccupancy(slots: BodySlots(), hands: HandSlots())

    public init(
        slots: BodySlots = BodySlots(), hands: HandSlots = HandSlots(), ammunition: Bool = false
    ) {
        self.slots = slots
        self.hands = hands
        self.ammunition = ammunition
    }

    /// True when the item occupies nothing at all, which is what makes it
    /// unequippable.
    public var isEmpty: Bool {
        slots.isEmpty && hands.isEmpty && !ammunition
    }

    /// True when the two items cannot be worn at the same time.
    ///
    /// Overlap in either half is a conflict, and an item that occupies nothing
    /// conflicts with nothing — including with itself, which is why `equip`
    /// refuses such an item outright instead of relying on this.
    public func conflicts(with other: Self) -> Bool {
        slots.overlaps(other.slots) || hands.overlaps(other.hands)
            || (ammunition && other.ammunition)
    }
}

/// One equippable base record reduced to what equipping needs from it.
nonisolated public struct EquippableItem: Equatable, Sendable {
    public let occupancy: EquipmentOccupancy
    /// WEAP or AMMO MODL — the world model an attachment loads. Nil for armour,
    /// whose geometry comes from its ARMA armatures instead.
    public let modelPath: String?
    /// WEAP DNAM animation type, which picks the sheath node. For AMMO, the
    /// weapon type that fires it: `.bow` or `.crossbow`. Nil for armour.
    public let animationType: Weapon.AnimationType?
    /// How good the item is when an NPC picks what to wear: the WEAP or AMMO
    /// base damage, or the ARMO armour rating.
    public let rating: Float
    /// WEAP DNAM speed, which scales a weapon's score when an NPC picks one; 1 otherwise.
    public var speed: Float = 1
    /// The WEAP `DATA` gold value, which breaks a tie when an NPC picks a weapon; 0 otherwise.
    public var goldValue: Int32 = 0
    /// The WEAP `DNAM` flags at `0x28` that decide whether an NPC picks the weapon.
    public var weaponFlags = Weapon.MoreFlags()
    /// The model of the WEAP `WNAM` static, which the player's weapon shows in both views.
    public var playerModelPath: String?

    public init(
        occupancy: EquipmentOccupancy,
        modelPath: String?,
        animationType: Weapon.AnimationType? = nil,
        rating: Float = 0
    ) {
        self.occupancy = occupancy
        self.modelPath = modelPath
        self.animationType = animationType
        self.rating = rating
    }

    /// A WEAP: held in a hand, with a world model of its own.
    public var isWeapon: Bool {
        !occupancy.hands.isEmpty && modelPath != nil
    }
}

/// Which slots each equippable base record in one plugin occupies. Single-plugin
/// and raw-FormID keyed. Separate from `ItemDefinitionStore`, which is the
/// inventory view and carries no body template.
nonisolated public struct EquipmentCatalog: Sendable {
    /// The hands a weapon takes when its ETYP link names nothing this plugin
    /// can resolve. Five vanilla WEAP records carry no ETYP at all — the
    /// unarmed pseudo-weapon among them — and the right hand is both what the
    /// retired animation-type heuristic returned for them and the hand the
    /// skeleton's `Weapon` attach node hangs off.
    public static let defaultWeaponHands = HandSlots.rightHand

    /// Equippable items by raw FormID: every ARMO with a body template, plus
    /// every WEAP and AMMO.
    public let items: [UInt32: EquippableItem]
    /// The EQUP graph the ETYP links were resolved through, kept so an
    /// inspector can show which slot an item resolved to.
    public let equipSlots: EquipSlotTable
    /// How many WEAP records fell back on `defaultWeaponHands` because their
    /// ETYP was absent or named no EQUP in this plugin.
    public let unresolvedEquipTypes: Int
    /// ARMO and WEAP skips here, plus the EQUP skips of `equipSlots`.
    public let skippedRecords: SkippedRecords

    public init(
        items: [UInt32: EquippableItem],
        equipSlots: EquipSlotTable = EquipSlotTable(),
        unresolvedEquipTypes: Int = 0,
        skippedRecords: SkippedRecords = SkippedRecords()
    ) {
        self.items = items
        self.equipSlots = equipSlots
        self.unresolvedEquipTypes = unresolvedEquipTypes
        self.skippedRecords = skippedRecords.merging(equipSlots.skippedRecords)
    }

    static func build(from file: ESMFile) -> EquipmentCatalog {
        build(from: LoadOrderPlugins(file: file))
    }

    /// Indexes every plugin's ARMO, WEAP and AMMO records against the EQUP records.
    /// Records that fail to decode drop out and later read as not equippable.
    public static func build(from loadOrder: LoadOrderPlugins) -> EquipmentCatalog {
        let equipSlots = EquipSlotTable(loadOrder: loadOrder)
        var unresolved = 0
        var skipped = SkippedRecords()
        let armors = ItemDefinitionStore.inheritingTemplates(
            loadOrder.indexRecords(of: "ARMO", skipped: &skipped) {
                try Armor(record: $0, localized: $1)
            }
        )
        // A shield's ETYP names the left hand, so it conflicts with a two-handed
        // weapon. Other vanilla armour carries no ETYP.
        var items = armors.mapValues { armor in
            EquippableItem(
                occupancy: EquipmentOccupancy(
                    slots: armor.bodyTemplate?.slots ?? BodySlots(),
                    hands: equipSlots.hands(of: armor.details.equipType) ?? HandSlots()
                ),
                modelPath: nil,
                rating: Float(armor.armorRating & 0xFFFF) / 100
            )
        }
        let weapons = ItemDefinitionStore.inheritingTemplates(
            loadOrder.indexRecords(of: "WEAP", skipped: &skipped) {
                try Weapon(record: $0, localized: $1)
            }
        )
        let staticModels = staticModelPaths(in: loadOrder)
        for (id, weapon) in weapons {
            let resolved = equipSlots.hands(of: weapon.equipType)
            if resolved == nil {
                unresolved += 1
            }
            var entry = EquippableItem(
                occupancy: EquipmentOccupancy(hands: resolved ?? defaultWeaponHands),
                modelPath: weapon.fields.modelPath,
                animationType: weapon.animationType,
                rating: Float(weapon.damage)
            )
            entry.speed = weapon.speed.isFinite && weapon.speed > 0 ? weapon.speed : 1
            entry.goldValue = weapon.itemValue.value
            entry.weaponFlags = weapon.moreFlags
            entry.playerModelPath = weapon.details.firstPersonModel
                .flatMap { staticModels[$0.rawValue] }
            items[id] = entry
        }
        items.merge(lightItems(in: loadOrder, skipped: &skipped)) { $1 }
        let ammunition = loadOrder.indexRecords(of: "AMMO", skipped: &skipped) {
            try Ammunition(record: $0, localized: $1)
        }
        for (id, ammo) in ammunition {
            items[id] = EquippableItem(
                occupancy: EquipmentOccupancy(ammunition: true),
                modelPath: ammo.fields.modelPath,
                animationType: ammo.flags.contains(.nonBolt) ? .bow : .crossbow,
                rating: ammo.damage
            )
        }
        return EquipmentCatalog(
            items: items,
            equipSlots: equipSlots,
            unresolvedEquipTypes: unresolved,
            skippedRecords: skipped
        )
    }

    /// A carried light is a torch: it takes the left hand
    /// (docs/skyrim/animation/actor-state-graph.md#drawn-hands).
    private static func lightItems(
        in loadOrder: LoadOrderPlugins, skipped: inout SkippedRecords
    ) -> [UInt32: EquippableItem] {
        loadOrder.indexRecords(of: "LIGH", skipped: &skipped) {
            try LightRecord(record: $0, localized: $1)
        }
        .filter { $0.value.flags.contains(.canBeCarried) }
        .mapValues { _ in
            EquippableItem(
                occupancy: EquipmentOccupancy(hands: .leftHand),
                modelPath: nil,
                rating: 0
            )
        }
    }

    /// Each `STAT` model path, for the `WNAM` model of the player's weapon. A static that
    /// fails to decode has none.
    private static func staticModelPaths(in loadOrder: LoadOrderPlugins) -> [UInt32: String] {
        var statics = SkippedRecords()
        return loadOrder.indexRecords(of: "STAT", skipped: &statics) { record, _ in
            try StaticObject(record: record).model?.path
        }
    }

    /// `item`'s entry, or nil when no loaded plugin describes it as equippable.
    public func item(_ item: FormID) -> EquippableItem? {
        items[item.rawValue]
    }

    /// What `item` occupies; `.none` when nothing describes it, which reads as
    /// "not equippable" everywhere it is used.
    public func occupancy(of item: FormID) -> EquipmentOccupancy {
        items[item.rawValue]?.occupancy ?? .none
    }
}
