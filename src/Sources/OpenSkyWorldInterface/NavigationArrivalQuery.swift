// Where an actor stands on the navmesh when it comes into the loaded area
// (docs/skyrim/actors/unloaded-actors.md#arriving-in-the-loaded-area).

import Foundation
public import OpenSkyFormatsCore
import simd

/// The place of a package that spreads its actors.
nonisolated public struct NavigationSpread: Equatable, Sendable {
    /// No place spreads its actors wider.
    public static let largestRadius: Float = 5000
    /// No point nearer to the centre than half the radius, or than this.
    static let clearedRadius: Float = 256

    public let center: SIMD3<Float>
    public let radius: Float
    /// A sandbox tries the preferred triangles first.
    public let triesPreferred: Bool
    /// At a new game the point lies at least half the radius away, in any direction.
    public var startsGame = false

    public init(center: SIMD3<Float>, radius: Float, triesPreferred: Bool = false) {
        self.center = center
        self.radius = min(max(radius, 0), Self.largestRadius)
        self.triesPreferred = triesPreferred
    }

    /// Whether the flat distance of `point` from the centre is one a random point may have.
    public func takes(_ point: SIMD3<Float>) -> Bool {
        let distance = simd_distance(SIMD2(point.x, point.y), SIMD2(center.x, center.y))
        return distance >= min(radius / 2, Self.clearedRadius) && distance <= radius
    }
}

nonisolated extension NavigationSpread {
    /// The distance from the centre a new game draws, between half the radius and the radius.
    public func startDistance(using random: inout SplitMix64) -> Float {
        radius * (1 + random.unitFloat()) / 2
    }

    /// A flat point in any direction, for a new game with no triangle far enough away.
    public func startPoint(seed: UInt64) -> SIMD2<Float> {
        var random = SplitMix64(seed: seed)
        let distance = startDistance(using: &random)
        let angle = random.unitFloat() * 2 * .pi
        return SIMD2(center.x, center.y) + SIMD2(cos(angle), sin(angle)) * distance
    }
}

/// A body the arriving actor keeps clear of.
nonisolated public struct NavigationBlocker: Equatable, Sendable {
    public let point: SIMD3<Float>
    public let radius: Float
    /// Only an arrival nearer to the body than this keeps clear of it.
    public let reach: Float

    public init(point: SIMD3<Float>, radius: Float, reach: Float = .infinity) {
        self.point = point
        self.radius = radius
        self.reach = reach
    }
}

nonisolated public struct NavigationArrivalQuery: Equatable, Sendable {
    /// Where the actor stands.
    public let point: SIMD3<Float>
    /// The radius of the actor's body.
    public let radius: Float
    /// Set for an actor inside a place that spreads its actors.
    public var spread: NavigationSpread?
    public var blockers: [NavigationBlocker] = []
    public var seed: UInt64 = 0

    public init(point: SIMD3<Float>, radius: Float) {
        self.point = point
        self.radius = radius
    }

    public func isClear(_ point: SIMD3<Float>) -> Bool {
        blockers.allSatisfy { Self.distance($0, point) >= $0.radius + radius }
    }

    /// The same query with only the bodies in reach of `start`.
    public func keepingBlockers(near start: SIMD3<Float>) -> Self {
        var query = self
        query.blockers = blockers.filter { Self.distance($0, start) <= $0.reach }
        return query
    }

    private static func distance(_ blocker: NavigationBlocker, _ point: SIMD3<Float>) -> Float {
        simd_distance(SIMD2(point.x, point.y), SIMD2(blocker.point.x, blocker.point.y))
    }
}
