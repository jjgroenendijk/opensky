// The ground a combat group searches, and what it has seen of it.
// See docs/skyrim/combat/search.md#the-area.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// A place that pulls the area toward it.
nonisolated struct CombatSearchWeight: Equatable, Sendable {
    /// The members' places count by the distance to their targets, up to this one.
    static let targetReach: Float = 4096
    static let leastShare: Float = 0.01

    var place: SIMD3<Float>
    var share: Float

    /// A member's own place, for an area with no search point.
    static func member(at place: SIMD3<Float>, targetDistance: Float) -> Self {
        let far = targetDistance / targetReach
        return Self(place: place, share: max(1 - far * far, leastShare))
    }
}

nonisolated enum CombatSearchArea {
    static let updateSeconds: Float = 5
    static let margin: Float = 256
    static let outdoorRadius: ClosedRange<Float> = 1280 ... 2048
    static let indoorRadius: ClosedRange<Float> = 768 ... 1280
    /// The old centre counts like a point with this much time left.
    static let oldCentreSeconds: Float = 20

    /// The area at a renewal, or at the start without an `old` one. Without points it stays,
    /// and the first one takes the members' places.
    static func area(
        of points: CombatSearchPoints, old: NavigationSearchArea?,
        members: [CombatSearchWeight], isIndoors: Bool
    ) -> NavigationSearchArea? {
        var weights = points.points.map {
            CombatSearchWeight(place: $0.place, share: $0.secondsLeft)
        }
        if let old {
            guard !weights.isEmpty else { return old }
            weights.append(CombatSearchWeight(place: old.centre, share: oldCentreSeconds))
        } else if weights.isEmpty {
            weights = members
        }
        return area(round: weights, radii: isIndoors ? indoorRadius : outdoorRadius)
    }

    private static func area(
        round weights: [CombatSearchWeight], radii: ClosedRange<Float>
    ) -> NavigationSearchArea? {
        guard let strongest = weights.max(by: { $0.share < $1.share })?.place else { return nil }
        let total = weights.reduce(0) { $0 + $1.share }
        let centre = weights.reduce(SIMD3<Float>.zero) { $0 + $1.place * ($1.share / total) }
        let farthest = weights.map { simd_distance($0.place, centre) }.max() ?? 0
        let radius = min(max(farthest + margin, radii.lowerBound), radii.upperBound)
        let offset = centre - strongest
        let distance = simd_length(offset)
        guard distance > radius else { return NavigationSearchArea(centre: centre, radius: radius) }
        return NavigationSearchArea(
            centre: strongest + offset * (radius / distance),
            radius: radius
        )
    }
}

/// The navmesh triangles of the area, and which of them a member saw.
nonisolated struct CombatSearchMap: Equatable, Sendable {
    static let markSeconds: Float = 1
    /// With a larger share than this seen, every mark goes away.
    static let fullShare: Float = 0.99
    /// The map follows a new area only after a change larger than these.
    static let centreChange: Float = 64
    static let radiusChange: Float = 128

    private(set) var area: NavigationSearchArea
    private(set) var tiles: [NavigationSearchTile]
    private(set) var seen: Set<NavigationTriangleID> = []

    var unseen: [NavigationSearchTile] {
        tiles.filter { !seen.contains($0.id) }
    }

    var seenShare: Float {
        tiles.isEmpty ? 0 : Float(seen.count) / Float(tiles.count)
    }

    var isFull: Bool {
        seenShare > Self.fullShare
    }

    func follows(_ next: NavigationSearchArea) -> Bool {
        simd_distance(next.centre, area.centre) > Self.centreChange
            || abs(next.radius - area.radius) > Self.radiusChange
    }

    /// Triangles that stay in the map keep their marks.
    mutating func move(to next: NavigationSearchArea, tiles nextTiles: [NavigationSearchTile]) {
        area = next
        tiles = nextTiles
        seen.formIntersection(nextTiles.map(\.id))
    }

    mutating func mark(_ found: Set<NavigationTriangleID>) {
        seen.formUnion(found)
    }

    mutating func clearMarks() {
        seen = []
    }
}
