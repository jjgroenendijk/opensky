// What 247 `GetIsUsedItemType` reads: the item an actor uses right now, and its kind.
// See docs/skyrim/scripting/condition-functions-world.md#actor-situation.

public import OpenSkyFormatsESM

nonisolated public struct UsedItemResolution: Equatable, Sendable {
    public static let empty = UsedItemResolution(item: nil, type: 0)
    /// Observed: `EatingRoot` and `DrinkingRoot` in `Skyrim.esm` test a food for this value.
    public static let food: UInt32 = 17

    public let item: ReferenceKey?
    public let type: UInt32

    public init(item: ReferenceKey?, type: UInt32) {
        self.item = item
        self.type = type
    }
}

nonisolated extension UsedItemResolution: ConditionResolution {}
