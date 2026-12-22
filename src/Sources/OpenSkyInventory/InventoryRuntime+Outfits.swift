// The two outfits of an actor. An outfit marks each copy it makes, and a change of outfit
// takes away exactly the marked copies. See docs/skyrim/items/inventory-state.md#outfits.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldState

/// Which of an actor's two outfits.
nonisolated enum OutfitSlot: CaseIterable, Sendable {
    /// The default outfit, which the gear routine puts on.
    case worn
    /// The sleep outfit, which the gear routine never puts on.
    case sleep
}

extension InventoryRuntime {
    /// The outfit a script set, else the one of the actor's record.
    func outfit(_ slot: OutfitSlot, of holder: InventoryHolder) -> FormID? {
        let state = inventory(of: holder)
        if let set = slot == .worn ? state.outfit : state.sleepOutfit {
            return set
        }
        let base: FormID
        switch holder.owner {
        case let .actor(own): base = own
        case .player: base = InventoryBaselineResolver.playerBase
        case .container, .generated: return nil
        }
        let roll = roll(of: holder)
        return switch slot {
        case .worn: baselines.defaultOutfit(ofActor: base, roll: roll)
        case .sleep: baselines.sleepOutfit(ofActor: base, roll: roll)
        }
    }

    /// The held copies that carry the mark of `outfit`, counted by item.
    func outfitPieces(_ outfit: FormID, of holder: InventoryHolder) -> [FormID: Int32] {
        itemCopies(of: holder).copies.keys.reduce(into: [:]) { pieces, raw in
            let item = FormID(raw)
            let marked = copies(of: item, in: holder).count { $0.outfit == outfit }
            pieces[item] = marked == 0 ? nil : Int32(marked)
        }
    }

    /// Gives `holder` the whole `outfit`, its leveled entries rolled anew. An embedded weapon
    /// the actor's 3D lacks is left out.
    func makeOutfit(_ outfit: FormID, for holder: InventoryHolder) {
        let roll = roll(of: holder).redrawn(at: store.nextJournalSequence)
        var lost: Set<FormID> = []
        if case let .actor(base) = holder.owner {
            lost = Set((embeddedWeaponPrunes.removed[base] ?? []).map(\.item))
        }
        var copy = ItemCopy()
        copy.outfit = outfit
        for stack in baselines.outfitStacks(outfit, roll: roll) ?? []
            where !lost.contains(stack.item)
        {
            _ = attempt {
                try add(
                    stack.item, count: stack.count, to: holder,
                    copies: Array(repeating: copy, count: Int(stack.count))
                )
            }
        }
    }

    /// Destroys every held copy with the mark of `outfit`. Other copies of the item stay.
    func destroyOutfit(_ outfit: FormID, of holder: InventoryHolder) {
        let items = outfitPieces(outfit, of: holder).keys.sorted { $0.rawValue < $1.rawValue }
        for item in items {
            let marked = copies(of: item, in: holder).filter { $0.outfit == outfit }
            for (copy, equal) in Dictionary(grouping: marked, by: \.unchosen) {
                _ = attempt {
                    try moving(copy, of: item) {
                        try remove(item, count: Int32(equal.count), from: holder)
                    }
                }
            }
        }
    }
}
