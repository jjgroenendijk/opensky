// What the player wears and holds, as the bar under an item menu counts it: the damage
// in the hands, and the difference another item would make.
// See docs/skyrim/ui/item-menu-bar.md#the-difference-in-brackets.

import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface

/// What a row's damage and armour rating are worked out from.
nonisolated public struct GearNumbers {
    let items: ItemDefinitionStore
    let stats: ShownGearStats

    /// Nil before the item records are there.
    public init?(items: ItemDefinitionStore?, stats: ShownGearStats) {
        guard let items else { return nil }
        self.items = items
        self.stats = stats
    }
}

nonisolated public struct WornGear: Equatable, Sendable {
    struct Held: Equatable, Sendable {
        var damage: Int
        var kind: Weapon.AnimationType?
    }

    struct Piece: Equatable, Sendable {
        var slots: BodySlots
        var rating: Int
    }

    var right: Held?
    var left: Held?
    /// The equipped ammunition's damage, with the kind of weapon that shoots it.
    var ammunition: Held?
    var pieces: [Piece] = []

    public static let none = Self()

    init() {}

    /// Reads the worn rows of the player's list; a row that is not worn counts for nothing.
    public init(rows: [InventoryMenuEntry], numbers: GearNumbers) {
        for row in rows where row.isEquipped {
            guard let gear = Self.gear(of: row, numbers: numbers) else { continue }
            switch gear {
            case let .weapon(held):
                let fillsBoth = Self.isTwoHanded(held.kind)
                if row.hands.contains(.rightHand) || fillsBoth {
                    right = held
                }
                if row.hands.contains(.leftHand), !fillsBoth {
                    left = held
                }
            case let .ammunition(held): ammunition = held
            case let .armour(piece): pieces.append(piece)
            }
        }
    }

    /// The bar's damage: both weapons, and the ammunition with a bow or a crossbow.
    var damage: Int {
        let shoots = right.map { Self.isRanged($0.kind) } ?? false
        return (right?.damage ?? 0) + (left?.damage ?? 0) + (shoots ? ammunition?.damage ?? 0 : 0)
    }

    /// `card` with the difference `row` would make. `isWorn` is a row the player wears.
    public func comparing(
        _ card: InventoryItemCard, row: InventoryMenuEntry, isWorn: Bool, numbers: GearNumbers
    ) -> InventoryItemCard {
        var card = card
        switch Self.gear(of: row, numbers: numbers) {
        case let .weapon(held): card.damageChange = change(toWeapon: held)
        case let .ammunition(held): card.damageChange = change(toAmmunition: held)
        case let .armour(piece):
            let replaced = pieces.filter { $0.slots.overlaps(piece.slots) }
            card.armourChange = isWorn ? 0 : piece.rating - replaced.map(\.rating).reduce(0, +)
        case nil: break
        }
        return card
    }

    /// Both hands count for every weapon. The ammunition moves with a change between a
    /// bow or a crossbow and another kind.
    func change(toWeapon held: Held) -> Int {
        let change = held.damage - (right?.damage ?? 0) - (left?.damage ?? 0)
        guard let right, let ammunition else { return change }
        if Self.isRanged(right.kind) {
            return held.kind == right.kind ? change : change - ammunition.damage
        }
        return Self.isRanged(held.kind) ? change + ammunition.damage : change
    }

    /// Nil unless the weapon in the right hand shoots this kind.
    func change(toAmmunition held: Held) -> Int? {
        guard let right, right.kind == held.kind else { return nil }
        return held.damage - (ammunition?.damage ?? 0)
    }

    private enum Gear {
        case weapon(Held), ammunition(Held), armour(Piece)
    }

    private static func gear(of row: InventoryMenuEntry, numbers: GearNumbers) -> Gear? {
        let (items, stats) = (numbers.items, numbers.stats)
        let level = row.copy?.level ?? 0
        if let weapon = items.weapon(row.item) {
            return .weapon(Held(
                damage: stats.damage(row.item, level) ?? Int(weapon.damage),
                kind: weapon.animationType
            ))
        }
        if let ammunition = items.ammunition[row.item.rawValue] {
            return .ammunition(Held(
                damage: stats.damage(row.item, level) ?? Int(ammunition.damage.rounded()),
                kind: ammunition.flags.contains(.nonBolt) ? .bow : .crossbow
            ))
        }
        guard let armour = items.armor[row.item.rawValue], let slots = armour.bodyTemplate?.slots
        else { return nil }
        // DNAM holds the rating times 100.
        let rating = stats.armour(row.item, level) ?? Float(armour.armorRating & 0xFFFF) / 100
        return .armour(Piece(slots: slots, rating: Int(rating.rounded())))
    }

    private static func isRanged(_ kind: Weapon.AnimationType?) -> Bool {
        kind == .bow || kind == .crossbow
    }

    private static func isTwoHanded(_ kind: Weapon.AnimationType?) -> Bool {
        isRanged(kind) || kind == .twoHandSword || kind == .twoHandAxe
    }
}

nonisolated extension ItemMenuBar {
    /// `card` with the difference its row would make. `isOwn` is a row of the player.
    public func comparing(
        _ card: InventoryItemCard?, with row: InventoryMenuEntry?, isOwn: Bool = true,
        numbers: GearNumbers?
    ) -> InventoryItemCard? {
        guard let card, let row, let numbers else { return card }
        return gear.comparing(card, row: row, isWorn: isOwn && row.isEquipped, numbers: numbers)
    }
}
