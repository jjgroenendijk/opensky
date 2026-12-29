// The ground and the doors of a searching group, as stored answers.

public import OpenSkyCombat
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

@MainActor
public final class FakeCombatSearch: CombatSearchWorld {
    public var isIndoors = false
    public var ground: [NavigationSearchTile] = []
    public var hasClearWalks = false
    public var loadDoors: [CombatSearchDoor] = []
    public private(set) var hunts: [CombatSearchHunt] = []
    public private(set) var fades: [ReferenceKey] = []
    public private(set) var returns: [ReferenceKey] = []

    public init() {}

    public func tiles(in area: NavigationSearchArea) -> [NavigationSearchTile] {
        ground.filter { area.holds($0.centre) }
    }

    /// Nothing hides a triangle here.
    public func seenTiles(
        of tiles: [NavigationSearchTile], by eye: NavigationSearchEye
    ) -> Set<NavigationTriangleID> {
        Set(tiles.filter { eye.faces($0.centre, within: NavigationSearchEye.reach) }.map(\.id))
    }

    public func ground(under point: SIMD3<Float>) -> SIMD3<Float>? {
        point
    }

    public func hasClearWalk(from _: SIMD3<Float>, to _: SIMD3<Float>) -> Bool {
        hasClearWalks
    }

    /// The way to every triangle costs nothing.
    public func spot(
        for _: ReferenceKey, _ hunt: CombatSearchHunt, where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        hunts.append(hunt)
        return ground.map(\.centre).filter(accepts).min {
            hunt.estimate.value(at: $0) < hunt.estimate.value(at: $1)
        }
    }

    public func doors(for _: ReferenceKey) -> [CombatSearchDoor] {
        loadDoors
    }

    public func fadeOut(_ key: ReferenceKey) {
        fades.append(key)
    }

    public func comeBack(_ key: ReferenceKey) {
        returns.append(key)
    }
}
