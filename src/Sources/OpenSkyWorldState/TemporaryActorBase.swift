// The temporary actor base of a leveled actor: a form of its own, made during play, that
// stays until the actor resets. See docs/skyrim/items/leveled-lists.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated public struct TemporaryActorBase: WorldStateComponent, Hashable, Sendable {
    public let base: ReferenceKey

    public static var componentKind: WorldStateComponentKind {
        .temporaryActorBase
    }

    public init(base: ReferenceKey) {
        self.base = base
    }
}

/// The temporary base a script placed an actor with, in the place of a record. It stays when
/// the actor resets.
nonisolated public struct PlacedTemporaryBase: WorldStateComponent, Hashable, Sendable {
    public let base: ReferenceKey

    public static var componentKind: WorldStateComponentKind {
        .placedTemporaryBase
    }

    public init(base: ReferenceKey) {
        self.base = base
    }
}

nonisolated extension WorldStateComponentKind {
    public static let temporaryActorBase = Self(
        rawValue: "temporaryActorBase", order: 62, affectsCellBuild: false
    )
    public static let placedTemporaryBase = Self(
        rawValue: "placedTemporaryBase", order: 63, affectsCellBuild: false
    )
}

extension WorldStateStore {
    /// The temporary base of the leveled actor `actor`, made on the first call after its
    /// roll.
    public func temporaryBase(
        of actor: ReferenceKey, in cell: CellSceneLocation?
    ) -> ReferenceKey {
        if let made = component(TemporaryActorBase.self, for: actor) {
            return made.base
        }
        let base = allocateGeneratedKey()
        set(TemporaryActorBase(base: base), for: actor, in: cell)
        return base
    }

    /// The temporary base a script placed `actor` with. Nil when it was placed with a record.
    public func placedTemporaryBase(of actor: ReferenceKey) -> ReferenceKey? {
        component(PlacedTemporaryBase.self, for: actor)?.base
    }

    /// The actor that has `base` now. Nil for any other form, and for the base an actor had
    /// before it reset.
    public func actor(withTemporaryBase base: ReferenceKey) -> ReferenceKey? {
        guard case .generated = base else { return nil }
        return sortedDirtyKeys().first {
            component(TemporaryActorBase.self, for: $0)?.base == base
        }
    }
}
