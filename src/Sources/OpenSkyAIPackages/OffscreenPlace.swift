// Where an actor of a cell that is not loaded stands, and the places it goes to.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// A cell and a point in it, loaded or not.
nonisolated public struct OffscreenPlace: Equatable, Sendable {
    /// The radius of a place that is a whole cell.
    public static let wholeCell = Float.greatestFiniteMagnitude
    /// A place reaches at least this far up and down.
    private static let smallestHeight: Float = 100

    public var location: CellSceneLocation
    /// The worldspace editor ID of an exterior `location`; nil for an interior.
    public var worldspace: String?
    public var point: SIMD3<Float>
    /// How near the point counts as being there.
    public var radius: Float
    /// The reference the place is near.
    public var reference: PackagePlaceReference?
    /// The angle an actor faces there: that of a heading or idle marker, or of its last step.
    public var heading: Float?

    public init(
        location: CellSceneLocation, worldspace: String?, point: SIMD3<Float>, radius: Float = 0
    ) {
        self.location = location
        self.worldspace = worldspace
        self.point = point
        self.radius = radius
    }

    /// The same cell of the same worldspace, ignoring case.
    public func sharesCell(with other: OffscreenPlace) -> Bool {
        location == other.location && worldspace?.lowercased() == other.worldspace?.lowercased()
    }

    /// The interior or the worldspace, in which a distance means something.
    var space: SceneSpace? {
        SceneSpace(location: location, worldspace: worldspace)
    }

    /// The radius, at least the smallest of the reference's kind.
    var reach: Float {
        max(radius, reference?.kind.smallestRadius ?? 0)
    }

    /// How far away `other` is; infinite in another interior or worldspace.
    func distance(to other: OffscreenPlace) -> Float {
        space == other.space ? simd_distance(point, other.point) : .infinity
    }

    /// Whether an actor here stands inside `area`, `within` its reach or another distance.
    func isInside(_ area: OffscreenPlace, within distance: Float? = nil) -> Bool {
        guard area.radius < Self.wholeCell else { return sharesCell(with: area) }
        let reach = distance ?? area.reach
        guard space == area.space else { return false }
        let offset = point - area.point
        return simd_length(SIMD2(offset.x, offset.y)) <= reach
            && abs(offset.z) <= max(Self.smallestHeight, reach)
    }

    /// The same space at `point`, facing the way it came.
    func moved(to point: SIMD3<Float>) -> OffscreenPlace {
        var place = self
        let step = point - self.point
        if simd_length(SIMD2(step.x, step.y)) > 0 {
            place.heading = NPCYawMath.heading(fromYaw: atan2(step.y, step.x))
        }
        place.point = point
        if case .exterior = location {
            place.location = .exterior(CellCoordinate(containing: point))
        }
        return place
    }

    /// As a place of a procedure's setup.
    var packagePlace: PackagePlace {
        PackagePlace(
            point: point, radius: Int32(clamping: Int(min(max(radius, 0), Float(Int32.max / 2)))),
            reference: reference, space: space
        )
    }
}

/// One point of a path in cells that are not loaded.
nonisolated public struct OffscreenPathPoint: Equatable, Sendable {
    public let place: OffscreenPlace
    /// The actor comes out of a load door here.
    public let isArrival: Bool

    public init(place: OffscreenPlace, isArrival: Bool = false) {
        self.place = place
        self.isArrival = isArrival
    }
}

/// The walk of an actor to a goal (docs/skyrim/actors/unloaded-actors.md#moving-while-unloaded).
nonisolated struct OffscreenWalk: Equatable, Sendable {
    enum Path: Equatable, Sendable {
        /// Asked for; the answer comes later.
        case wanted
        case points([OffscreenPathPoint])
        case noRoute
    }

    /// A radius of 0 counts as this.
    static let smallestRadius: Float = 35
    /// How far the goal's reference may move before the walk asks for a new path.
    private static let slack: Float = 300
    private static let actorSlack: Float = 100
    private static let tolerance: Float = 0.1

    let goal: OffscreenPlace
    let radius: Float
    var path = Path.wanted

    init(to goal: OffscreenPlace, within radius: Float) {
        self.goal = goal
        self.radius = radius > 0 ? radius : Self.smallestRadius
    }

    func leads(to other: OffscreenPlace) -> Bool {
        let slack = other.reference?.kind == .actor ? Self.actorSlack : Self.slack
        return goal.distance(to: other) <= slack
    }

    /// Moves `place` along the path by at most `distance`. A load door is used at once, and a
    /// door into a loaded cell ends the walk there. Returns what is left of the distance, or
    /// nil while the path goes on.
    mutating func advance(
        _ place: inout OffscreenPlace, by distance: Float, isLoaded: (OffscreenPlace) -> Bool
    ) -> Float? {
        guard case var .points(points) = path else { return nil }
        var left = distance
        defer { path = .points(points) }
        while let next = points.first {
            if next.isArrival {
                place = next.place
                points.removeFirst()
                if isLoaded(place) {
                    return left
                }
                continue
            }
            let rest = Self.length(from: place, along: points).map { $0 - radius }
            if let rest, rest <= Self.tolerance {
                return left
            }
            guard left > 0 else { return nil }
            let leg = simd_distance(place.point, next.place.point)
            let step = min(left, leg, rest ?? .infinity)
            left -= step
            if step >= leg {
                place = place.moved(to: next.place.point)
                points.removeFirst()
            } else {
                place = place.moved(
                    to: simd_mix(place.point, next.place.point, SIMD3(repeating: step / leg))
                )
            }
        }
        return left
    }

    /// The path left, or nil while a load door lies ahead.
    private static func length(
        from place: OffscreenPlace, along points: [OffscreenPathPoint]
    ) -> Float? {
        guard !points.contains(where: \.isArrival) else { return nil }
        var length: Float = 0
        var last = place.point
        for point in points {
            length += simd_distance(last, point.place.point)
            last = point.place.point
        }
        return length
    }
}
