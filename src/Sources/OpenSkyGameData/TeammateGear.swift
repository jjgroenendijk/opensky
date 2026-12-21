// What a teammate wears after armour or a weapon changes hands with the player: per body
// slot, the held armour with the highest rating for that actor.
// See docs/skyrim/items/inventory-equipment.md#the-armour-pick.

import Foundation
public import OpenSkyFormatsESM

nonisolated extension EquipmentCatalog {
    /// The armour a teammate wears from `held`, in pick order. Slots go low bit first; a slot
    /// of `locked` is left alone. In each, a strictly higher score wins. On a tie a given
    /// item with a higher gold value wins, else the first found. A later slot's pick takes
    /// off any earlier pick it overlaps.
    public func teammateArmour(_ held: [HeldGear], locked: BodySlots = BodySlots()) -> [FormID] {
        let armour = candidates(held).filter {
            $0.item.isWornArmour && !$0.item.occupancy.slots.isEmpty
        }
        var picks: [GearCandidate] = []
        for bit in 0 ..< UInt32.bitWidth {
            let slot = BodySlots(rawValue: 1 << UInt32(bit))
            guard !locked.contains(slot) else { continue }
            var best: GearCandidate?
            for candidate in armour where candidate.item.occupancy.slots.contains(slot) {
                guard let current = best else {
                    best = candidate
                    continue
                }
                let winsTie = candidate.gear.isGiven && candidate.rating == current.rating
                    && candidate.goldValue > current.goldValue
                if candidate.rating > current.rating || winsTie {
                    best = candidate
                }
            }
            guard let best, !picks.contains(where: { $0.gear.id == best.gear.id })
            else { continue }
            picks.removeAll { $0.item.occupancy.conflicts(with: best.item.occupancy) }
            picks.append(best)
        }
        return picks.map(\.gear.id)
    }
}

nonisolated extension EquipmentCatalog.GearCandidate {
    fileprivate var rating: Float {
        gear.armourScore ?? item.rating
    }
}
