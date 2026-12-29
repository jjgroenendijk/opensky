// The shell of a flight outside combat: the actor leaves its package, runs, and takes its
// package up again when the flight ends (docs/skyrim/combat/fleeing.md#outside-a-fight).

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

extension PackageCoordinator {
    /// `actor` flees from `threat`. One that flees already gets one more threat. False for an
    /// actor that is not loaded or that fights.
    @discardableResult
    public func startFlight(of actor: ReferenceKey, from threat: ReferenceKey) -> Bool {
        if escapes[actor] != nil {
            escapes[actor]?.add(threat)
            return true
        }
        guard
            let world, registeredActors[actor] != nil,
            world.packageActorActivity(actor) != .fighting, !world.packageActorIsDown(actor)
        else { return false }
        escapes[actor] = ActorFlight(from: threat)
        suspend(actor)
        world.stopPackageActor(actor)
        return true
    }

    public func isFleeing(_ actor: ReferenceKey) -> Bool {
        escapes[actor] != nil
    }

    /// Every actor that flees from `threat` stops, and takes its package up again.
    public func endFlights(from threat: ReferenceKey) {
        for actor in escapes.keys.sorted() where escapes[actor]?.threats[threat] != nil {
            escapes[actor] = nil
            world?.stopPackageActor(actor)
            resume(actor)
        }
    }

    func advanceFlights(by delta: Float) {
        guard let world, !escapes.isEmpty else { return }
        for actor in escapes.keys.sorted() {
            guard var flight = escapes[actor] else { continue }
            guard registeredActors[actor] != nil else {
                escapes[actor] = nil
                continue
            }
            // Combat replaces the flight, and hands the actor back to its package itself.
            guard
                world.packageActorActivity(actor) != .fighting, !world.packageActorIsDown(actor),
                let feet = world.packageActorPosition(actor)
            else {
                escapes[actor] = nil
                resume(actor)
                continue
            }
            let senses = FlightSenses(
                actor: feet, isIndoors: isIndoors(actor, world: world),
                isHostileToPlayer: world.packageActorIsHostileToPlayer(actor),
                threats: flight.threats.keys.reduce(into: [:]) { found, threat in
                    found[threat] = world.packageFlightThreat(threat, of: actor)
                }
            )
            switch flight.advance(senses, by: delta, distances: settings.flight) {
            case .none: escapes[actor] = flight
            case .end:
                escapes[actor] = nil
                resume(actor)
            case let .run(foe, looksForDoor):
                run(actor, &flight, from: looksForDoor ? .doors(foe) : .foe, senses: senses)
                escapes[actor] = flight
            }
        }
    }

    private func isIndoors(_ actor: ReferenceKey, world: any PackageWorld) -> Bool {
        if case .interior = world.packageActorSpace(actor) {
            return true
        }
        return false
    }

    /// A run that first tries the load doors away from a foe, or goes at once.
    private enum FlightStart {
        case doors(SIMD3<Float>)
        case foe
    }

    private func run(
        _ actor: ReferenceKey, _ flight: inout ActorFlight, from start: FlightStart,
        senses: FlightSenses
    ) {
        guard let world else { return }
        if case let .doors(foe) = start {
            let doors = ActorFlight.doors(
                among: world.packageFlightDoors(for: actor), actor: senses.actor, foe: foe,
                isIndoors: senses.isIndoors
            )
            for door in doors {
                var move = PackageMove(actor, to: door.arrival, gait: .run)
                move.space = door.space
                move.limits.flight = flight.search(senses, headsForDoor: true)
                if world.movePackageActor(move) == .started {
                    return flight.started(toDoor: true)
                }
            }
        }
        guard !flight.isRunning else { return }
        var move = PackageMove(actor, to: senses.actor, gait: .run)
        move.limits.flight = flight.search(senses, headsForDoor: false)
        if world.movePackageActor(move) == .started {
            flight.started(toDoor: false)
        }
    }
}
