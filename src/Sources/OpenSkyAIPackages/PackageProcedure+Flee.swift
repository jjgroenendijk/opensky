// The Flee procedure that runs from somebody
// (docs/skyrim/combat/fleeing.md#the-run-without-a-door).

import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// A "Distance to Flee" of this or less leaves the usual distances in place.
    static let usualFleeDistance: Float = 100

    private var ownFleeDistance: Float? {
        setup.far > Self.usualFleeDistance ? setup.far : nil
    }

    /// The actor runs while its threat is nearer than this.
    func tooNear(_ senses: PackageSenses) -> Float {
        ownFleeDistance ?? senses.flightDistances.tooNear(isIndoors: senses.isIndoors)
    }

    /// The path search picks where the run ends, so the walk is asked for from the actor's
    /// own place.
    mutating func flee(
        from threat: SIMD3<Float>, _ senses: PackageSenses, distance: Float
    ) -> [PackageProcedureCommand] {
        guard distance < tooNear(senses) else {
            state = .complete
            return [.stop]
        }
        guard state == .waiting else { return [] }
        flight = NavigationFlight(
            threats: [threat], origin: senses.actor,
            clearance: ownFleeDistance ?? ActorFlight.runDistance(isIndoors: senses.isIndoors),
            headsForDoor: false, radius: setup.radius
        )
        return move(to: senses.actor)
    }
}
