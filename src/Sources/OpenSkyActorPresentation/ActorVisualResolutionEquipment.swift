// Runtime equipment in visual resolution. The equipped set replaces the DOFT
// chain rather than merging with it. ARMA DNAM priority orders worn parts and
// does not hide them (Orcish boots at 10 draw over the cuirass at 5), so parts
// sort by priority and the BOD2 slot mask does the hiding. A bad equipped FormID
// is a reason-tagged skip. See docs/skyrim/actors/actor-resolution.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyWorldInterface

/// Skeleton nodes a rigid attachment can hang from, observed with
/// `openskycli skeleton`. See docs/skyrim/actors/actor-resolution.md.
nonisolated public enum ActorAttachmentBone: Sendable {
    /// The drawn right-hand weapon node, under `NPC R Hand [RHnd]`.
    public static let drawnWeapon = "Weapon"
    /// The drawn left-hand node, under `NPC L Hand [LHnd]`.
    public static let drawnOffHand = "Shield"
    /// The node equipped arrows or bolts hang from, on the spine.
    public static let quiver = "Quiver"
    /// The node of an AMMO model that holds the quiver and its arrows. The model's
    /// other shape is the single arrow on the string, which the quiver does not show.
    public static let quiverSubtree = "ArrowQuiver"

    /// The node a drawn weapon hangs from: a bow is held in the left hand, a crossbow in the
    /// right (docs/skyrim/items/inventory-equipment.md#where-a-bow-hangs).
    public static func drawnNode(for type: Weapon.AnimationType?, offHand: Bool) -> String {
        offHand || type == .bow ? drawnOffHand : drawnWeapon
    }

    /// The node a sheathed weapon of `type` hangs from. Nil for hand-to-hand and
    /// unknown types, which stay in the hand.
    public static func sheathNode(for type: Weapon.AnimationType?) -> String? {
        switch type {
        case .oneHandSword: "WeaponSword"
        case .oneHandDagger: "WeaponDagger"
        case .oneHandAxe: "WeaponAxe"
        case .oneHandMace: "WeaponMace"
        case .twoHandSword, .twoHandAxe, .staff: "WeaponBack"
        case .bow, .crossbow: "WeaponBow"
        case .other, nil: nil
        }
    }
}

/// One resolved body part with the ARMA DNAM draw priority that orders it.
nonisolated public struct PrioritizedPart: Equatable, Sendable {
    public let part: ResolvedBodyPart
    /// DNAM priority for the resolved gender. 0 for a DNAM-less ARMA, which
    /// is the naked-body level and therefore sorts first.
    public let priority: UInt8
}

/// The worn pieces one resolve pass drew from, whichever source supplied them.
nonisolated public struct WornEquipment: Sendable {
    public let armors: [Armor]
    public let attachments: [ResolvedAttachment]

    public init(armors: [Armor], attachments: [ResolvedAttachment] = []) {
        self.armors = armors
        self.attachments = attachments
    }
}

/// The part of `ActorVisualResolver` that picks what an actor wears and holds: the
/// outfit chain, the carried picks, and the hand attachments.
nonisolated struct ActorOutfitResolver: Sendable {
    let armors: [UInt32: Armor]
    let outfits: [UInt32: Outfit]
    let leveledItems: [UInt32: LeveledList]
    let equipment: EquipmentCatalog
    let leveling: LeveledListRoller
    let combatStyles: [UInt32: CombatStyle]
    let races: [UInt32: Race]

    /// DOFT -> OTFT -> INAM entries, each an ARMO or an LVLI rolled by `roll` (else for
    /// the base), as `InventoryBaselineResolver.outfitStacks` rolls it. Any unusable
    /// link throws: the gate forbids silently rendering the actor naked.
    func outfitPieces(
        of appearance: ResolvedActorAppearance, roll: LeveledRoll? = nil
    ) throws -> [Armor] {
        guard let outfitID = appearance.defaultOutfit.value else { return [] }
        guard let outfit = outfits[outfitID.rawValue] else {
            throw ActorVisualError.brokenOutfitChain(
                outfit: outfitID, item: nil, reason: .missingOutfitRecord
            )
        }
        let actorRoll = roll ?? leveling.roll(forActor: appearance.base)
        let roll = OutfitRoll(outfit: outfitID, owner: actorRoll)
        var pieces: [Armor] = []
        for item in outfit.items {
            var ancestors: Set<UInt32> = []
            try appendPieces((item, 1), roll: roll, ancestors: &ancestors, into: &pieces)
        }
        return pieces
    }

    private struct OutfitRoll {
        let outfit: FormID
        let owner: LeveledRoll
    }

    /// One INAM entry: an ARMO directly, or the entries an LVLI roll returns.
    /// `ancestors` tracks only the active chain so duplicate siblings stay legal
    /// while cycles throw.
    private func appendPieces(
        _ entry: (item: FormID, count: Int32),
        roll: OutfitRoll,
        ancestors: inout Set<UInt32>,
        into pieces: inout [Armor]
    ) throws {
        let (item, count) = entry
        if let armor = armors[item.rawValue] {
            pieces.append(armor)
            return
        }
        guard let list = leveledItems[item.rawValue] else {
            throw ActorVisualError.brokenOutfitChain(
                outfit: roll.outfit, item: item, reason: .danglingItem
            )
        }
        guard ancestors.insert(item.rawValue).inserted else {
            throw ActorVisualError.brokenOutfitChain(
                outfit: roll.outfit, item: item, reason: .leveledListCycle
            )
        }
        defer { ancestors.remove(item.rawValue) }
        guard !list.entries.isEmpty else {
            throw ActorVisualError.brokenOutfitChain(
                outfit: roll.outfit, item: item, reason: .emptyLeveledList
            )
        }
        let picks = leveling.roll(list, count: count, by: roll.owner)
        for pick in picks {
            try appendPieces(
                (pick.entry.reference, pick.count), roll: roll,
                ancestors: &ancestors, into: &pieces
            )
        }
    }

    /// Splits a runtime equipped set, kept in FormID order, into armour, hand attachments,
    /// and the quiver. The `leftHand` item hangs off the off-hand node, and a pair draws
    /// twice. Without one, a second one-handed weapon is the left one (dual wield).
    func wornEquipment(
        _ equipped: [FormID],
        _ leftHand: LeftHandHold? = nil,
        skips: inout [AppearanceSkip]
    ) -> WornEquipment {
        wornEquipment(equipped, leftHand, isPlayer: false, skips: &skips)
    }

    func wornEquipment(
        _ equipped: [FormID],
        _ leftHand: LeftHandHold?,
        of appearance: ResolvedActorAppearance,
        skips: inout [AppearanceSkip]
    ) -> WornEquipment {
        let isPlayer = appearance.base == MenuRecordData.playerBase
        return wornEquipment(equipped, leftHand, isPlayer: isPlayer, skips: &skips)
    }

    /// The player's weapon shows its `WNAM` static's model instead of `MODL`, in both views
    /// (docs/skyrim/formats/item-records.md#weap).
    func wornEquipment(
        _ equipped: [FormID],
        _ leftHand: LeftHandHold?,
        isPlayer: Bool,
        skips: inout [AppearanceSkip]
    ) -> WornEquipment {
        var armors: [Armor] = []
        var attachments: [ResolvedAttachment] = []
        var rightHandTaken = false
        for item in equipped {
            if let armor = self.armors[item.rawValue] {
                armors.append(armor)
                continue
            }
            if
                let entry = equipment.item(item), entry.occupancy.ammunition,
                let path = entry.modelPath
            {
                attachments.append(ResolvedAttachment(
                    modelPath: path,
                    bone: ActorAttachmentBone.quiver,
                    subtree: ActorAttachmentBone.quiverSubtree
                ))
                continue
            }
            guard
                let entry = equipment.item(item),
                !entry.occupancy.hands.isEmpty,
                let modelPath = (isPlayer ? entry.playerModelPath : nil) ?? entry.modelPath
            else {
                skips.append(AppearanceSkip(subject: item, reason: .unrenderableEquipment))
                continue
            }
            let hands: [Bool] = if let leftHand, leftHand.item == item {
                leftHand.paired ? [false, true] : [true]
            } else {
                [
                    entry.occupancy.hands == .leftHand
                        ||
                        (leftHand == nil && rightHandTaken && entry.occupancy
                            .hands == .rightHand)
                ]
            }
            for offHand in hands {
                rightHandTaken = rightHandTaken || !offHand
                attachments.append(ResolvedAttachment(
                    modelPath: modelPath,
                    bone: ActorAttachmentBone.drawnNode(
                        for: entry.animationType, offHand: offHand
                    ),
                    sheathBone: ActorAttachmentBone.sheathNode(for: entry.animationType),
                    isWeapon: true
                ))
            }
        }
        return WornEquipment(armors: armors, attachments: attachments)
    }
}

nonisolated extension ActorVisualResolver {
    /// Worn parts in ARMA DNAM draw order: ascending priority, ties in resolve order.
    /// `enumerated()` gives a stable tie-break, since `sorted(by:)` is not stable.
    static func inDrawOrder(_ parts: [PrioritizedPart]) -> [ResolvedBodyPart] {
        parts.enumerated()
            .sorted { lhs, rhs in
                (lhs.element.priority, lhs.offset) < (rhs.element.priority, rhs.offset)
            }
            .map(\.element.part)
    }
}
