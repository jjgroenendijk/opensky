// A dragon with a patrol to a Sky Marker, an Orbit, or a Hover is in the air from the start: it
// cruises with no take-off clip. See docs/skyrim/world/dragon-package-flight.md#the-cruise-start.

public import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension DragonFlightCoordinator {
    /// The dragon leaves its flight and starts as one whose 3D has just been attached
    /// (docs/skyrim/world/dragon-package-flight.md#the-place-set-up).
    public func startAnew(_ actor: ReferenceKey) {
        guard let world, attached.remove(actor) != nil else { return }
        drop(actor, world: world)
        packageCircles[actor] = nil
        hoverPoints[actor] = nil
    }

    /// A flyer whose 3D has just been attached, with a patrol to a Sky Marker, an Orbit, or a
    /// Hover, is at the marker, the centre, or the hover point, cruising. Its graph hears of it
    /// later. A Hover then starts to hover where it is.
    func startInTheAir(_ candidate: DragonFlightCandidate, world: any DragonFlightWorld) {
        guard
            flights[candidate.key] == nil,
            let place = airPlace(of: candidate, world: world),
            goal(for: candidate).isAirborne, world.holdForFlight(candidate.key) != nil
        else { return }
        flights[candidate.key] = DragonFlightState(
            feet: place.point, yaw: place.yaw, phase: .cruising
        )
        dueCruises.insert(candidate.key)
        show(candidate.key, world: world)
    }

    /// How far above its target a dragon with a grab is set up
    /// (docs/skyrim/world/dragon-grab.md#the-end).
    private static let grabPlaceHeight: Float = 1000

    /// The place set-up (docs/skyrim/world/dragon-package-flight.md#the-place-set-up).
    private func airPlace(
        of candidate: DragonFlightCandidate, world: any DragonFlightWorld
    ) -> (point: SIMD3<Float>, yaw: Float)? {
        switch candidate.packageFlight {
        case let .skyMarker(marker, _): (marker.point, marker.yaw)
        case let .orbit(orbit): (orbit.center, candidate.yaw)
        case let .hover(point, _): (point, candidate.yaw)
        case let .grab(grab):
            world.grabTarget(grab.target).map {
                ($0.feet + SIMD3(0, 0, Self.grabPlaceHeight), candidate.yaw)
            }
        case .point, .ground, .perch, nil: nil
        }
    }

    /// A dragon without its graph does not move, and an event it cannot hear would be lost.
    /// Once the graph runs, a due cruise start tells it.
    func holdsStill(_ actor: ReferenceKey, world: any DragonFlightWorld) -> Bool {
        if world.flightGraphIsStarting(actor) {
            return true
        }
        if dueCruises.remove(actor) != nil {
            // The phase is 2 already, so the first passing idle is the cruise.
            let idle = world.takeOffClips(
                for: actor, action: DragonFlightGraphNames.takeOffAction
            ).first
            world.raiseFlightEvent(idle?.event ?? DragonFlightGraphNames.cruiseStart, on: actor)
        }
        return false
    }

    func show(_ actor: ReferenceKey, world: any DragonFlightWorld) {
        guard let state = flights[actor] else { return }
        let inputs = DragonFlightGraphNames.inputs(state, settings: settings)
        world.moveFlying(actor, state: state, inputs: inputs)
    }
}
