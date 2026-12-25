// Which model the crafting menu shows for its selected row.
// See docs/skyrim/ui/item-preview.md#which-model.

import OpenSkyFormatsESM
import OpenSkyGameData

@MainActor
struct CraftingMenuPreview {
    let owner: CraftingMenuCoordinator

    func model() -> ItemPreviewModel? {
        guard let world = owner.world, let row = owner.model.selected else { return nil }
        let index = Int(row.tag)
        switch owner.mode {
        case .create, .improve:
            return owner.recipes.indices.contains(index)
                ? owner.recipes[index].created.flatMap(world.previewModel) : nil
        case .alchemy:
            // A potion that is ready stays, whatever ingredient is selected.
            if let potion = world.potionModelItem {
                return world.previewModel(ofItem: potion)
            }
            return owner.ingredients.indices.contains(index)
                ? world.previewModel(ofItem: owner.ingredients[index].id) : nil
        case .enchanting:
            return owner.enchanting.pick(of: row).flatMap { enchantingModel(of: $0, in: world) }
        }
    }

    /// Once an item and an enchantment are chosen, the item with it stays in every list but
    /// Disenchant.
    private func enchantingModel(
        of pick: CraftingMenuEnchanting.Pick, in world: any CraftingMenuWorld
    ) -> ItemPreviewModel? {
        if case let .destroy(item) = pick {
            return world.previewModel(ofItem: item)
        }
        let selection = owner.enchanting.selection
        if let item = selection.item, !selection.bases.isEmpty {
            return world.previewModel(ofItem: item)
        }
        switch pick {
        case let .destroy(item), let .item(item):
            return world.previewModel(ofItem: item)
        case let .gem(gem):
            return world.previewModel(ofItem: gem.item)
        case let .base(base):
            return base.displayObject.flatMap(world.modelPath).map {
                ItemPreviewModel(path: $0, style: .effect)
            }
        }
    }
}
