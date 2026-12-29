// What a searching group asks of the world.
// See docs/skyrim/combat/search.md.

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// A load door a searcher may look behind.
nonisolated public struct CombatSearchDoor: Equatable, Sendable {
    public var key: ReferenceKey
    public var place: SIMD3<Float>
    /// Where a walker stands to use it.
    public var standing: SIMD3<Float>

    public init(key: ReferenceKey, place: SIMD3<Float>, standing: SIMD3<Float>) {
        self.key = key
        self.place = place
        self.standing = standing
    }
}

/// A search for the spot with the smallest sum of the way to it and what `estimate` adds.
nonisolated public struct CombatSearchHunt: Equatable, Sendable {
    public var estimate = NavigationSpotEstimate.none
    /// Without a spot that fits, the nearest to one is taken.
    public var takesNearest = false
    /// The ground the way keeps to.
    public var area: CombatWalk.Zone?
    public var avoids: [CombatWalk.Zone] = []

    public init() {}
}

@MainActor
public protocol CombatSearchWorld {
    var isIndoors: Bool { get }
    func tiles(in area: NavigationSearchArea) -> [NavigationSearchTile]
    /// Those of `tiles` that a member at `eye` sees.
    func seenTiles(
        of tiles: [NavigationSearchTile], by eye: NavigationSearchEye
    ) -> Set<NavigationTriangleID>
    /// The navmesh point under a place, or the nearest one to it.
    func ground(under point: SIMD3<Float>) -> SIMD3<Float>?
    /// Whether a straight walk over the navmesh is free.
    func hasClearWalk(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool
    func spot(
        for key: ReferenceKey, _ hunt: CombatSearchHunt, where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>?
    /// The load doors of the loaded cells. Empty for a race that opens no doors.
    func doors(for key: ReferenceKey) -> [CombatSearchDoor]
    func fadeOut(_ key: ReferenceKey)
    /// Turns the actor by half a turn at once and fades it back in.
    func comeBack(_ key: ReferenceKey)
}

/// A world without a navmesh and doors.
public struct NoCombatSearch: CombatSearchWorld {
    public init() {}

    public var isIndoors: Bool {
        false
    }

    public func tiles(in _: NavigationSearchArea) -> [NavigationSearchTile] {
        []
    }

    public func seenTiles(
        of _: [NavigationSearchTile], by _: NavigationSearchEye
    ) -> Set<NavigationTriangleID> {
        []
    }

    public func ground(under _: SIMD3<Float>) -> SIMD3<Float>? {
        nil
    }

    public func hasClearWalk(from _: SIMD3<Float>, to _: SIMD3<Float>) -> Bool {
        false
    }

    public func spot(
        for _: ReferenceKey, _: CombatSearchHunt, where _: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        nil
    }

    public func doors(for _: ReferenceKey) -> [CombatSearchDoor] {
        []
    }

    public func fadeOut(_: ReferenceKey) {}

    public func comeBack(_: ReferenceKey) {}
}

extension CombatLoopWorld {
    public var combatSearch: any CombatSearchWorld {
        NoCombatSearch()
    }
}
