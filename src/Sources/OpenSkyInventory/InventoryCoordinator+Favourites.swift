// Favourites and their hotkeys: the inventory menu marks an item, a number key 1 to
// 8 uses it. See docs/skyrim/ui/inventory-menu.md.

public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
import OpenSkyWorldState

extension InventoryCoordinator.FavouriteItems {
    public var playerFavourites: FavouritesState {
        coordinator.runtime?.store
            .component(FavouritesState.self, for: .player) ?? FavouritesState()
    }

    @discardableResult
    public func toggleFavourite(_ item: FormID) -> FavouriteOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        let favourites = playerFavourites
        runtime.store.set(favourites.toggling(item), for: .player)
        return favourites
            .contains(item) ? .unmarked(coordinator.name(of: item)) :
            .marked(coordinator.name(of: item))
    }

    /// Binds `slot` to `item`, which becomes a favourite if it was not one.
    @discardableResult
    func bindHotkey(_ slot: Int, to item: FormID) -> FavouriteOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        guard let bound = playerFavourites.binding(item, to: slot) else { return .badSlot(slot) }
        runtime.store.set(bound, for: .player)
        return .bound(coordinator.name(of: item), slot: slot)
    }

    /// The carried item `slot` names, or why there is none.
    public func hotkeyItem(_ slot: Int) -> Result<FormID, FavouriteOutcome> {
        guard let runtime = coordinator.runtime else { return .failure(.unavailable) }
        guard FavouritesState.hotkeySlots.contains(slot) else { return .failure(.badSlot(slot)) }
        guard let item = playerFavourites.hotkeys[slot] else { return .failure(.emptySlot(slot)) }
        guard runtime.inventory.count(of: item, in: runtime.player) > 0 else {
            return .failure(.notCarried(coordinator.name(of: item)))
        }
        return .success(item)
    }
}

nonisolated extension FavouriteOutcome {
    public var text: String {
        switch self {
        case .unavailable: InventoryCore.noRuntimeText
        case let .marked(name): "\(name) is a favourite."
        case let .unmarked(name): "\(name) is no longer a favourite."
        case let .bound(name, slot): "Hotkey \(slot) uses \(name)."
        case let .badSlot(slot): "Hotkey \(slot) does not exist; use 1 to 8."
        case let .emptySlot(slot): "Hotkey \(slot) has no favourite."
        case let .notCarried(name): "The player carries no \(name)."
        }
    }
}
