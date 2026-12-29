// What a searching combat group and a fleeing fighter ask the navmesh: the triangles of an
// area, those that a member sees, and the best spot by a way and what is left after it.
// See docs/skyrim/combat/search.md#the-shared-map.

import Foundation
import simd

/// One navmesh triangle of a searched area.
nonisolated public struct NavigationSearchTile: Equatable, Sendable {
    public let id: NavigationTriangleID
    public let centre: SIMD3<Float>
    /// How many of its edges lead to another triangle.
    public let openEdges: Int

    public init(id: NavigationTriangleID, centre: SIMD3<Float>, openEdges: Int) {
        self.id = id
        self.centre = centre
        self.openEdges = openEdges
    }
}

/// The ground that a group searches.
nonisolated public struct NavigationSearchArea: Equatable, Sendable {
    /// A height difference counts this many times.
    public static let heightShare: Float = 3

    public var centre: SIMD3<Float>
    public var radius: Float

    public init(centre: SIMD3<Float>, radius: Float) {
        self.centre = centre
        self.radius = radius
    }

    public func holds(_ point: SIMD3<Float>) -> Bool {
        var offset = point - centre
        offset.z *= Self.heightShare
        return simd_length(offset) <= radius
    }
}

/// Where one member stands and looks.
nonisolated public struct NavigationSearchEye: Equatable, Sendable {
    /// A member of a searching group sees this far.
    public static let reach: Float = 1536

    public var feet: SIMD3<Float>
    /// The way it faces, radians from +X.
    public var facing: Float

    public init(feet: SIMD3<Float>, facing: Float) {
        self.feet = feet
        self.facing = facing
    }

    /// Whether a place lies within `reach` and in the half circle in front.
    public func faces(_ place: SIMD3<Float>, within reach: Float) -> Bool {
        let offset = place - feet
        guard simd_length(offset) <= reach else { return false }
        return offset.x * cosf(facing) + offset.y * sinf(facing) >= 0
    }
}

/// What a search without one goal adds to the length of the way, so the first spot it takes
/// has the smallest sum.
nonisolated public enum NavigationSpotEstimate: Equatable, Sendable {
    case none
    /// The straight distance to this place.
    case toward(SIMD3<Float>)
    /// The distance still missing to be this far from the place.
    case away(from: SIMD3<Float>, distance: Float)

    public func value(at point: SIMD3<Float>) -> Float {
        switch self {
        case .none: 0
        case let .toward(place): simd_distance(point, place)
        case let .away(place, distance): max(distance - simd_distance(point, place), 0)
        }
    }
}
