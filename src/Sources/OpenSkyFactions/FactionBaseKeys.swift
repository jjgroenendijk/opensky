// Which store entry holds an actor's ranks: its base record, or the reference itself.
// See docs/skyrim/scripting/papyrus-faction-natives.md#faction-ranks.

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Maps a reference to the key that its relationship and faction ranks are stored under.
@MainActor
public final class FactionBaseKeys {
    private struct Base {
        /// Nil for a leveled base, which the game makes for one reference.
        var record: ReferenceKey?
        var isUnique = false
    }

    private let baselines: ActorFactionBaselineResolver?
    private let pluginName: String?
    private let relationships: RelationshipStore
    private let placedBase: (ReferenceKey) -> FormID?
    /// Both answers walk the template chain.
    private let bases = BaselineMemo<FormID, Base>()

    public init(
        baselines: ActorFactionBaselineResolver?, pluginName: String?,
        relationships: RelationshipStore, placedBase: @escaping (ReferenceKey) -> FormID?
    ) {
        self.baselines = baselines
        self.pluginName = pluginName
        self.relationships = relationships
        self.placedBase = placedBase
    }

    /// Two actors of one base share their relationship ranks. The player keeps its own key,
    /// because nothing else has its base.
    public func relationshipKey(of key: ReferenceKey) -> ReferenceKey {
        base(of: key)?.record ?? key
    }

    /// Only an actor with a Unique base keeps its faction ranks on the base.
    public func factionKey(of key: ReferenceKey) -> ReferenceKey {
        guard let base = base(of: key), base.isUnique else { return key }
        return base.record ?? key
    }

    private func base(of key: ReferenceKey) -> Base? {
        guard key != .player, let placed = placedBase(key) else { return nil }
        return bases.value(for: placed) {
            guard
                let pluginName,
                let record = relationships.resolvedID(placed, fromPlugin: pluginName),
                let baselines, (baselines.templates.leveledBase(of: placed) ?? placed) == placed
            else { return Base() }
            return Base(
                record: ReferenceKey(resolved: record),
                isUnique: baselines.baseline(for: placed).isUnique
            )
        }
    }
}
