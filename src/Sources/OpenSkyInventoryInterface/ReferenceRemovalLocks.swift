// The worn items a script equipped with `abPreventRemoval`. The game keeps such an item
// on: an equip whose slots need it off fails (docs/formats/armor.md#equip-rule).

public import OpenSkyFormatsESM
public import OpenSkyWorldState

nonisolated public struct ReferenceRemovalLocks: WorldStateComponent, Hashable, Sendable {
    /// Sorted and unique.
    public let items: [FormID]

    public static var componentKind: WorldStateComponentKind {
        .removalLocks
    }

    public init(items: [FormID]) {
        self.items = Set(items.map(\.rawValue)).sorted().map(FormID.init(stored:))
    }

    public func contains(_ item: FormID) -> Bool {
        items.contains(item)
    }
}

nonisolated extension WorldStateComponentKind {
    /// A lock changes no geometry; equips read it.
    public static let removalLocks = Self(
        rawValue: "removalLocks", order: 56, affectsCellBuild: false
    )
}
