// Which model an item menu shows for an item. See docs/skyrim/ui/item-preview.md#which-model.

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMenus
public import OpenSkySessionInterface

public enum ItemPreviewReads {
    /// A book shows its inventory art, and a weapon its first-person model.
    public static func model(
        of item: FormID?, in inventory: any InventoryPort
    ) -> ItemPreviewModel? {
        guard let item, let runtime = inventory.runtime else { return nil }
        let items = runtime.inventory.baselines.items
        let definition = items.definition(item)
        let path = items.bookModels[item.rawValue]
            ?? inventory.equipment?.catalog.item(item)?.playerModelPath
            ?? definition?.modelPath
        return path.map { ItemPreviewModel(path: $0, isLight: definition?.family == .light) }
    }
}
