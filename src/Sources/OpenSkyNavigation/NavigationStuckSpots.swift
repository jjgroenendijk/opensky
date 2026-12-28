// The places where walkers got stuck. Every path bends round them, and they go with their cell.
// See docs/skyrim/ai/path-fitting.md#stuck-spots.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated struct NavigationStuckSpot: Equatable, Sendable {
    /// `fDefaultStaticAvoidNodeRadius`.
    static let radius: Float = 32
    /// A new spot nearer than this joins an old one.
    static let joinDistance: Float = 25

    let place: SIMD3<Float>
    var radius = Self.radius
}

nonisolated extension RuntimeNavigationGraph {
    /// Notes a place where a walker got stuck. Nothing happens beside the navmesh.
    public mutating func addStuckSpot(at place: SIMD3<Float>) {
        guard let navmesh = triangle(holding: place)?.navmesh else { return }
        var spots = stuckSpots[navmesh] ?? []
        let known = spots.firstIndex {
            simd_distance($0.place, place) < NavigationStuckSpot.joinDistance
        }
        if let known {
            spots[known].radius = max(
                spots[known].radius,
                simd_distance(spots[known].place, place) + NavigationStuckSpot.radius
            )
        } else {
            spots.append(NavigationStuckSpot(place: place))
        }
        stuckSpots[navmesh] = spots
    }

    public func isInStuckSpot(_ place: SIMD3<Float>) -> Bool {
        guard let navmesh = triangle(holding: place)?.navmesh else { return false }
        return stuckSpots[navmesh]?.contains { simd_distance($0.place, place) <= $0.radius } == true
    }
}
