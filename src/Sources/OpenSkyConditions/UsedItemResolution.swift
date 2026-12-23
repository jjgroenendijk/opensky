// What 247 `GetIsUsedItemType` reads: the item an actor uses right now, and its kind.
// See docs/skyrim/scripting/condition-functions-world.md#actor-situation.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct UsedItemResolution: Equatable, Sendable {
    public static let empty = UsedItemResolution(item: nil, type: 0)
    /// The kind numbers of the function, which are not the record type numbers.
    private static let kinds: [FourCC: UInt32] = [
        "ACTI": 0, "ARMO": 1, "BOOK": 2, "CONT": 3, "DOOR": 4, "INGR": 5, "LIGH": 6,
        "MISC": 7, "STAT": 8, "TREE": 10, "WEAP": 12, "NPC_": 13, "ALCH": 17, "KEYM": 19,
        "AMMO": 20, "FLOR": 21, "FURN": 22, "SLGM": 97
    ]

    static func kind(of recordType: FourCC) -> UInt32? {
        kinds[recordType]
    }

    public let item: ReferenceKey?
    public let type: UInt32

    public init(item: ReferenceKey?, type: UInt32) {
        self.item = item
        self.type = type
    }

    /// The use of an object with this base record. Nil for a record the function has no
    /// kind for.
    public init?(item: ReferenceKey, recordType: FourCC) {
        guard let kind = Self.kinds[recordType] else { return nil }
        self.init(item: item, type: kind)
    }
}

nonisolated extension UsedItemResolution: ConditionResolution {}
