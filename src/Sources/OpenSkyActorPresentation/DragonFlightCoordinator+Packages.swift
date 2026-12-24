// A dragon out of a fight flies where its package sends it: round a point, or onto
// the perch of a sit package, or along the Sky Markers of a patrol. See
// docs/skyrim/world/dragon-flight.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// Where the dragon's package sends it.
nonisolated public enum DragonPackageFlight: Equatable, Sendable {
    case point(SIMD3<Float>)
    /// Down, where the package walks it.
    case ground
    case skyMarker(SkyMarker, radius: Float)
    case perch(ReferenceKey)
}

extension DragonFlightCoordinator {
    /// The normal flight package circles its point at a radius drawn from this range, at
    /// the point's height + 1000.
    static let packageRadii: ClosedRange<Float> = 3000 ... 3500
    static let packageHeight: Float = 1000
    /// A package point counts as reached this far outside its circle, flat.
    static let packageArrivalMargin: Float = 512

    /// The radius of `actor`'s circle, drawn once for each package point.
    func packageRadius(of actor: ReferenceKey, around point: SIMD3<Float>) -> Float {
        if let drawn = packageCircles[actor], drawn.point == point {
            return drawn.radius
        }
        let span = Self.packageRadii.upperBound - Self.packageRadii.lowerBound
        let radius = Self.packageRadii.lowerBound + span * packageRandom.unitFloat()
        packageCircles[actor] = (point, radius)
        return radius
    }

    /// A perch that is not loaded keeps the dragon circling where it is.
    func goal(
        for candidate: DragonFlightCandidate, flight: DragonPackageFlight, perches: [DragonPerch]
    ) -> DragonFlightGoal {
        switch flight {
        case let .point(point):
            return .circle(
                center: point + SIMD3(0, 0, Self.packageHeight),
                radius: packageRadius(of: candidate.key, around: point)
            )
        case .ground:
            return .ground(nil)
        case let .skyMarker(marker, radius):
            return .marker(marker.point, radius: radius)
        case let .perch(furniture):
            let perch = perches.first { $0.reference == furniture }
            return perch.map(DragonFlightGoal.perch) ?? .circle(
                center: candidate.feet, radius: packageRadius(
                    of: candidate.key,
                    around: candidate.feet
                )
            )
        }
    }

    /// A perched dragon whose package walks it leaves its perch without a take-off
    /// (docs/skyrim/world/dragon-package-flight.md#travel).
    func walksOffPerch(_ candidate: DragonFlightCandidate) -> Bool {
        flights[candidate.key]?.phase == .perched && candidate.packageFlight == .ground
            && candidate.target == nil && orders[candidate.key] == nil && !candidate.isDead
    }

    static func reached(
        _ flight: DragonPackageFlight, state: DragonFlightState, radius: Float
    ) -> Bool {
        switch flight {
        case let .point(point):
            let flat = SIMD2(state.feet.x - point.x, state.feet.y - point.y)
            return state.phase.isFlying && simd_length(flat) < radius + packageArrivalMargin
        case .ground:
            return false
        case .skyMarker:
            return state.phase == .cruising && state.hasReachedMarker
        case let .perch(furniture):
            return state.phase == .perched && state.perch?.reference == furniture
        }
    }
}
