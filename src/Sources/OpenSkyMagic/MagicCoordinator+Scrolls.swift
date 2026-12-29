// A scroll that an actor cast is used up
// (docs/skyrim/combat/npc-casting.md#staffs-and-scrolls).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface

extension MagicCoordinator.CasterBridge {
    /// Takes one copy from the caster, and empties the hand that cast it when too few are
    /// left for the hands that hold them.
    func useUpScroll(_ spell: ReferenceKey, by caster: ReferenceKey) {
        guard
            let runtime = coordinator.caster, let hand = runtime.castingHand,
            let scroll = runtime.spellbook.record(spell), case .scroll = scroll.record,
            let holder = coordinator.world.actorValueHolder(for: caster),
            let inventory = coordinator.world.inventory,
            let item = coordinator.effects?.effects.loadOrderFormID(scroll.id)
        else { return }
        let owner = InventoryHolder(actor: holder)
        guard
            let left = attempt({ try inventory.remove(item, count: 1, from: owner) })?
                .count(of: item)
        else { return }
        let book = runtime.spellbook
        let holding = SpellHand.allCases.filter { book.state(of: holder).spell(in: $0) == spell }
        guard !book.takesBothHands(scroll) else {
            if left < 1 {
                holding.forEach { book.unequip($0, on: holder) }
            }
            return
        }
        if left < holding.count {
            book.unequip(hand, on: holder)
        }
    }
}
