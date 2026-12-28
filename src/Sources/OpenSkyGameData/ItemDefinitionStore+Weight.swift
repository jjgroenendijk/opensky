// The weight the game counts for an item. Ammunition and the lockpick have none outside
// survival mode. See docs/skyrim/items/inventory-equipment.md#items-with-no-weight.

public import OpenSkyFormatsESM

nonisolated extension ItemDefinitionStore {
    /// The game's own lockpick, the only one the rule covers.
    static let weightlessLockpick = FormID(0x0000_000A)

    /// One piece of `item`, -1 for an item with no weight, and 0 for an unknown one.
    public func weight(of item: FormID, inSurvivalMode: Bool) -> Float {
        guard let definition = definition(item) else { return 0 }
        let isWeightless = definition.family == .ammunition || item == Self.weightlessLockpick
        return isWeightless && !inSurvivalMode ? -1 : definition.weight
    }
}

@MainActor
extension ItemDefinitionStore {
    public func weight(of item: FormID) -> Float {
        weight(of: item, inSurvivalMode: isSurvivalMode())
    }

    /// The weight a card shows and a sum adds: never below 0.
    public func shownWeight(of item: FormID) -> Float {
        max(0, weight(of: item))
    }
}
