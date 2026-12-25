// The pure reads behind the off-screen schedule's adapter: where an actor stands, and whether
// a place is loaded.

public import OpenSkyAIPackages
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
public import OpenSkyWorldState

nonisolated public enum OffscreenRoster {
    /// The persistent placed actors and the actors the location records name, in key
    /// order, without the player.
    public static func keys(
        placements: [PersistentPlacement], unique: [ReferenceKey: ReferenceKey]
    ) -> [ReferenceKey] {
        let placed = placements.compactMap { $0.actorBase == nil ? nil : $0.key }
        return Set(placed).union(unique.values).subtracting([.player]).sorted()
    }

    /// The actor where its deltas put it, or nil when it is not an enabled actor. An enable
    /// parent decides for its child (docs/skyrim/physics/traps.md).
    public static func actor(
        _ key: ReferenceKey, plugin: PluginPlacement, enabling: EnableParentResolver,
        delta: ReferenceStateDelta?
    ) -> OffscreenActor? {
        guard
            let base = plugin.entry.placedActor?.base, enabling.isEnabled(plugin.entry)
        else { return nil }
        let state = ReferenceState(baseline: plugin.entry).applying(delta)
        let moved = delta?.component(ReferenceRelocation.self)
        let place = OffscreenPlace(
            location: moved?.location ?? plugin.home,
            worldspace: moved.map(\.worldspace) ?? plugin.worldspace,
            point: state.transform.position
        )
        return OffscreenActor(key: key, base: base, place: place)
    }

    /// Where an actor made in play stands, or nil when it is not one or is disabled.
    static func spawnedPlace(_ delta: ReferenceStateDelta) -> OffscreenPlace? {
        guard
            let spawned = delta.component(ReferenceSpawnState.self),
            delta.component(ReferenceEnableState.self)?.isEnabled != false
        else { return nil }
        let moved = delta.component(ReferenceRelocation.self)
        return OffscreenPlace(
            location: moved?.location ?? spawned.location,
            worldspace: moved.map(\.worldspace) ?? spawned.worldspace,
            point: delta.component(ReferenceTransformOverride.self)?.position
                ?? spawned.placement.position
        )
    }

    /// Where the editor placed the reference.
    public static func editorPlace(of plugin: PluginPlacement, radius: Float) -> OffscreenPlace {
        OffscreenPlace(
            location: plugin.home, worldspace: plugin.worldspace,
            point: ReferenceState(baseline: plugin.entry).transform.position, radius: radius
        )
    }

    /// An interior is loaded when it is resident; an exterior cell also needs the resident
    /// worldspace to be its own.
    public static func isLoaded(
        _ place: OffscreenPlace, resident: Set<CellSceneLocation>, worldspace: String?
    ) -> Bool {
        guard resident.contains(place.location) else { return false }
        guard case .exterior = place.location else { return true }
        return worldspace != nil && worldspace?.lowercased() == place.worldspace?.lowercased()
    }
}
