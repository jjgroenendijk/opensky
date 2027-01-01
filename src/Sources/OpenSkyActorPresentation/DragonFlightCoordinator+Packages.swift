// A dragon out of a fight flies where its package sends it: round a point, or onto
// the perch of a sit package, or along the Sky Markers of a patrol. See
// docs/skyrim/world/dragon-flight.md.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

extension DragonFlightCoordinator {
    /// The normal flight package circles its point at a radius drawn from this range, at
    /// the point's height + 1000.
    static let packageRadii: ClosedRange<Float> = 3000 ... 3500
    static let packageHeight: Float = 1000
    /// A package point counts as reached this far outside its circle, flat.
    static let packageArrivalMargin: Float = 512

    /// The radius of `actor`'s circle, drawn once for each package point and each lap. A new
    /// circle ends the path of the old one.
    func packageRadius(
        of actor: ReferenceKey, around point: SIMD3<Float>,
        in radii: ClosedRange<Float> = packageRadii
    ) -> Float {
        if let drawn = packageCircles[actor], drawn.point == point {
            return drawn.radius
        }
        let span = radii.upperBound - radii.lowerBound
        let radius = radii.lowerBound + span * packageRandom.unitFloat()
        packageCircles[actor] = (point, radius)
        return radius
    }

    /// A perch that is not loaded keeps the dragon circling where it is.
    func goal(
        for candidate: DragonFlightCandidate, flight: PackageFlightTarget, perches: [DragonPerch]
    ) -> DragonFlightGoal {
        if case .hover = flight {} else {
            hoverPoints[candidate.key] = nil
        }
        switch flight {
        case let .point(point):
            return .circle(
                center: point + SIMD3(0, 0, Self.packageHeight),
                radius: packageRadius(of: candidate.key, around: point)
            )
        case .ground:
            return .ground(nil)
        case let .orbit(orbit):
            if packageCircles[candidate.key]?.point != orbit.center {
                flights[candidate.key]?.startNewPath()
            }
            return .circle(
                center: orbit.center,
                radius: packageRadius(of: candidate.key, around: orbit.center, in: orbit.radii)
            )
        case let .hover(point, radius):
            guard let state = flights[candidate.key], hovers(state, of: candidate.key, at: point)
            else { return .marker(point, radius: radius) }
            // It keeps its heading: a point far ahead along it.
            let ahead = SIMD3(cos(state.yaw), sin(state.yaw), 0) * Self.hoverSight
            return .hover(facing: state.feet + ahead, height: point.z)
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
        case let .grab(grab):
            return grabGoal(for: candidate, grab: grab)
        }
    }

    /// A perched dragon whose package walks it leaves its perch without a take-off
    /// (docs/skyrim/world/dragon-package-flight.md#travel).
    func walksOffPerch(_ candidate: DragonFlightCandidate) -> Bool {
        flights[candidate.key]?.phase == .perched && candidate.packageFlight == .ground
            && candidate.target == nil && orders[candidate.key] == nil && !candidate.isDead
    }

    /// Tells the package that its flight got there. The next orbit draws a new circle.
    func reportPackageArrival(
        of candidate: DragonFlightCandidate, state: DragonFlightState,
        world: any DragonFlightWorld
    ) {
        let key = candidate.key
        let radius = packageCircles[key]?.radius ?? Self.packageRadii.upperBound
        guard
            let flight = candidate.packageFlight,
            Self.reached(flight, state: state, radius: radius)
        else { return }
        world.flightReachedPackageTarget(key)
        if case .orbit = flight {
            packageCircles[key] = nil
        }
    }

    private static let hoverSight: Float = 10000

    /// True from when the dragon reached the hover point, or started at it.
    private func hovers(
        _ state: DragonFlightState, of actor: ReferenceKey, at point: SIMD3<Float>
    ) -> Bool {
        if state.hasReachedMarker || state.feet == point {
            hoverPoints[actor] = point
        }
        return hoverPoints[actor] == point
    }

    static func reached(
        _ flight: PackageFlightTarget, state: DragonFlightState, radius: Float
    ) -> Bool {
        switch flight {
        case let .point(point):
            let flat = SIMD2(state.feet.x - point.x, state.feet.y - point.y)
            return state.phase.isFlying && simd_length(flat) < radius + packageArrivalMargin
        case .ground:
            return false
        case .orbit:
            return state.hasFlownLap
        case .hover:
            return state.phase == .hovering
        case .skyMarker:
            return state.phase == .cruising && state.hasReachedMarker
        case let .perch(furniture):
            return state.phase == .perched && state.perch?.reference == furniture
        case .grab:
            return false
        }
    }
}
