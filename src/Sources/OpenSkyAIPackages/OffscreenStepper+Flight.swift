// The straight legs of a flyer that no loaded cell holds
// (docs/skyrim/world/dragon-package-flight.md#without-3d).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd

extension OffscreenStepper {
    /// What the update did with the actor.
    var stepKind: OffscreenStep.Kind {
        if hasFlown {
            return .flies
        }
        return wasPut ? .placed : walk == nil ? .stays : .walks
    }

    /// Flies straight at `goal`, with no turn, no speeding up, and no collision. True once it
    /// is there; the time left over goes into the next leg.
    mutating func fly(to goal: OffscreenPlace, at speed: Float) -> Bool {
        guard case .exterior = here.location, here.space == goal.space, speed > 0
        else { return false }
        let leg = simd_distance(here.point, goal.point)
        let reach = speed * seconds
        guard reach < leg else {
            seconds -= leg / speed
            if leg > 0 {
                here = here.moved(to: goal.point)
                hasFlown = true
            }
            return true
        }
        seconds = 0
        if reach > 0 {
            here = here.moved(
                to: simd_mix(here.point, goal.point, SIMD3(repeating: reach / leg))
            )
            hasFlown = true
        }
        return false
    }

    /// An Orbit goes to the centre plus its height and flies no circle; a Hover goes to its
    /// point. The flyer stays there.
    mutating func flyToPoint(
        _ machine: PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard let flightSpeed, let point = machine.setup.destination else { return nil }
        var goal = session.place(of: leaf, objectLists: objectLists) ?? here
        goal.point = point
        return fly(to: goal, at: flightSpeed) ? .success : nil
    }

    /// Nothing is carried here: the flyer goes straight to the target, which then dies with no
    /// killer (docs/skyrim/world/dragon-grab.md#the-end).
    mutating func grabTarget(of machine: PackageProcedureMachine) -> OffscreenEnd? {
        guard
            let key = machine.setup.targets.first, !world.packageGrabTargetIsLost(key),
            let target = world.offscreenTarget(key)
        else { return .failure }
        guard let flightSpeed, fly(to: target.place, at: flightSpeed) else { return nil }
        _ = world.packageAction(.kill(key), actor: session.actor.key)
        return .success
    }

    /// A flyer flies to its perch and never sits. Any other actor walks to its seat.
    mutating func goToSeat(
        _ machine: PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard let flightSpeed, leaf.kind == .sit else {
            return goToTarget(machine, leaf: leaf, within: Self.seatRadius)
        }
        if
            let key = targets(of: machine, leaf: leaf).first,
            let perch = world.offscreenTarget(key)?.place, fly(to: perch, at: flightSpeed)
        {
            face(perch)
        }
        return nil
    }

    /// True once the actor is at a marker of its patrol. A flyer reaches a Sky Marker only at
    /// the end of its leg.
    mutating func reaches(_ marker: OffscreenPlace) -> Bool {
        if let flightSpeed, isSkyMarker(marker) {
            return fly(to: marker, at: flightSpeed)
        }
        return here.isInside(marker, within: OffscreenWalk.smallestRadius)
            || go(to: marker, within: OffscreenWalk.smallestRadius)
    }

    /// The seconds a flyer needs to a Sky Marker; nil when the actor walks to `marker`.
    func flightSeconds(to marker: OffscreenPlace) -> Float? {
        guard
            let flightSpeed, flightSpeed > 0, isSkyMarker(marker), here.space == marker.space
        else { return nil }
        return simd_distance(here.point, marker.point) / flightSpeed
    }

    private func isSkyMarker(_ marker: OffscreenPlace) -> Bool {
        marker.reference.map { world.packageIsSkyMarker($0.key) } ?? false
    }
}
