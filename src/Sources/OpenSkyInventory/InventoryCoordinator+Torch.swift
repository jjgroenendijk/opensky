// The player's light burning down, each frame of the player's update.
// See docs/formats/lighting.md.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface

extension InventoryCoordinator {
    /// One frame of the player's light. Call it from the player's own update, which does
    /// not run in a menu.
    public func advanceTorch(delta: Float) {
        guard let equipment, let runtime else { return }
        let items = runtime.inventory.baselines.items
        let held = equipment.equipped(on: runtime.player).lazy.compactMap { item in
            items.definition(item).flatMap { definition in
                definition.family == .light ? definition.burnSeconds.map { (item, $0) } : nil
            }
        }.first
        guard case let .burnedOut(item) = torchBurn.advance(held: held, delta: delta) else {
            return
        }
        equipment.unequip(item, on: runtime.player)
        _ = attempt { try runtime.inventory.remove(item, count: 1, from: runtime.player) }
    }
}
