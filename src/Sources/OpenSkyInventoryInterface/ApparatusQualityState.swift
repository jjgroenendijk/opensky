// The quality `Apparatus.SetQuality` gave an apparatus record. Kept on the player's delta,
// so the save carries it. See docs/skyrim/formats/item-records.md.

public import OpenSkyFormatsESM
public import OpenSkyWorldState

nonisolated public struct ApparatusQualityState: WorldStateComponent, Hashable, Sendable {
    /// By the raw FormID of the `APPA` record.
    public private(set) var values: [UInt32: Int32]

    public static var componentKind: WorldStateComponentKind {
        .apparatusQualities
    }

    public init(values: [UInt32: Int32] = [:]) {
        self.values = values
    }

    public subscript(item: FormID) -> Int32? {
        get { values[item.rawValue] }
        set { values[item.rawValue] = newValue }
    }
}

nonisolated extension WorldStateComponentKind {
    public static let apparatusQualities = Self(
        rawValue: "apparatusQualities", order: 58, affectsCellBuild: false
    )
}
