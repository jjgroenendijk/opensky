// What each frame of the player's own update does to the inventory: the light burns down,
// and the drop fan starts again. See docs/skyrim/formats/lighting.md.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface

extension InventoryCoordinator {
    /// One frame of the player's light. Call it from the player's own update, which does
    /// not run in a menu. `swimming` takes the hand models off while true. The drop fan
    /// starts again here, so only the drops of one visit to a menu fan out.
    public func advanceTorch(delta: Float, swimming: Bool) {
        if delta > 0 {
            runtime?.resetDropFan()
        }
        TorchBurnStep(owner: self).advance(delta: delta, swimming: swimming)
    }

    /// The player's model was built again, as after a load: the light starts full.
    public func refillTorch() {
        torchBurn.refill()
    }
}

extension InventoryCoordinator {
    /// Burns the held light down and takes it away once it burns out.
    struct TorchBurnStep {
        unowned let owner: InventoryCoordinator

        func advance(delta: Float, swimming: Bool) {
            guard let equipment = owner.equipment, let runtime = owner.runtime else { return }
            let items = runtime.inventory.baselines.items
            let held = equipment.equipped(on: runtime.player).lazy.compactMap { item in
                items.definition(item).flatMap { definition in
                    definition.family == .light ? definition.burnSeconds.map { (item, $0) } : nil
                }
            }.first
            guard case let .burnedOut(item) = owner.torchBurn.advance(
                held: held, delta: delta, handsOff: swimming
            ) else {
                return
            }
            equipment.unequip(item, on: runtime.player)
            _ = attempt { try runtime.inventory.remove(item, count: 1, from: runtime.player) }
        }
    }
}
