// Which row of a gear list shows the best in class star. Values in, marks out.
// See docs/skyrim/ui/inventory-menu.md#list-data.

import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface

/// The groups that each have one star.
nonisolated enum GearClass: Hashable, Sendable {
    case oneHanded
    case twoHanded
    case ranged
    case ammunition
    /// A piece of armour counts for the lowest body slot it covers, from 0.
    case armour(slot: Int)

    init?(_ type: Weapon.AnimationType?) {
        switch type {
        case .oneHandSword, .oneHandDagger, .oneHandAxe, .oneHandMace: self = .oneHanded
        case .twoHandSword, .twoHandAxe: self = .twoHanded
        case .bow, .crossbow: self = .ranged
        case .other, .staff, nil: return nil
        }
    }
}

nonisolated public struct BestInClass {
    private let items: ItemDefinitionStore
    private let stats: ShownGearStats

    public init(items: ItemDefinitionStore, stats: ShownGearStats) {
        self.items = items
        self.stats = stats
    }

    struct Candidate: Equatable, Sendable {
        var gearClass: GearClass
        /// The damage or armour rating the menu shows, as a whole number.
        var rating: Int
        var value: Int32
    }

    /// The indices of the rows that get a star.
    func marks(_ entries: [InventoryMenuEntry]) -> Set<Int> {
        Self.best(entries.map(candidate), split: entries.count)
    }

    func marks(
        container: [InventoryMenuEntry], player: [InventoryMenuEntry]
    ) -> (container: Set<Int>, player: Set<Int>) {
        let split = container.count
        let best = Self.best((container + player).map(candidate), split: split)
        return (
            best.filter { $0 < split },
            Set(best.filter { $0 >= split }.map { $0 - split })
        )
    }

    /// One index for each class. Rows from `split` on are the player's, and they win a full
    /// tie with a container's row. On one side the first row wins.
    static func best(_ rows: [Candidate?], split: Int) -> Set<Int> {
        var leaders: [GearClass: (row: Candidate, index: Int)] = [:]
        for (index, row) in rows.enumerated() {
            guard let row, row.rating > 0 else { continue }
            guard let leader = leaders[row.gearClass] else {
                leaders[row.gearClass] = (row, index)
                continue
            }
            let isBetter = (row.rating, row.value) > (leader.row.rating, leader.row.value)
            if isBetter || (row == leader.row && leader.index < split && index >= split) {
                leaders[row.gearClass] = (row, index)
            }
        }
        return Set(leaders.values.map(\.index))
    }

    private func candidate(_ entry: InventoryMenuEntry) -> Candidate? {
        let level = entry.copy?.level ?? 0
        if let weapon = items.weapon(entry.item) {
            return GearClass(weapon.animationType).map {
                Candidate(
                    gearClass: $0,
                    rating: stats.damage(entry.item, level) ?? Int(weapon.damage),
                    value: entry.value
                )
            }
        }
        if let ammunition = items.ammunition[entry.item.rawValue] {
            let shown = stats.damage(entry.item, level).map(Float.init) ?? ammunition.damage
            return Candidate(
                gearClass: .ammunition, rating: Int(shown.rounded()), value: entry.value
            )
        }
        guard
            let armour = items.armor[entry.item.rawValue],
            let slots = armour.bodyTemplate?.slots.rawValue, slots != 0
        else { return nil }
        // DNAM holds the rating times 100.
        let base = Float(armour.armorRating & 0xFFFF) / 100
        let shown = stats.armour(entry.item, level) ?? base
        return Candidate(
            gearClass: .armour(slot: slots.trailingZeroBitCount),
            rating: Int(shown.rounded()), value: entry.value
        )
    }
}
