// The flights in a save: a dragon in the air goes on from its saved place, and one on the ground
// makes no cruise start (docs/skyrim/world/dragon-package-flight.md#the-cruise-start).

public import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension DragonFlightCoordinator {
    /// Whether each loaded dragon flies. One that takes off, lands, or perches is left out: its
    /// clip is not in a save, so it starts again.
    public func savedFlights() -> [ReferenceKey: Bool] {
        var saved = waitingFlights
        for actor in attached {
            switch phase(of: actor) {
            case .grounded: saved[actor] = false
            case .cruising, .hovering: saved[actor] = true
            default: saved[actor] = nil
            }
        }
        return saved
    }

    /// Drops the flights of the replaced world. Each dragon takes its own when it is loaded.
    public func resumeFlights(_ flights: [ReferenceKey: Bool]) {
        self.flights = [:]
        dueCruises = []
        packageCircles = [:]
        hoverPoints = [:]
        grabs = [:]
        grabOrders = [:]
        grabLoads = [:]
        waitingFlights = flights
    }

    /// A dragon of the replaced world stays still until the one of the save comes.
    func waitsForLoad(_ actor: ReferenceKey) -> Bool {
        attached.contains(actor) && waitingFlights[actor] != nil
    }

    /// True when a save says whether this newly loaded dragon flies. The behaviour graph is not
    /// in a save, so a flying one tells its graph again.
    func resumeFlight(
        _ candidate: DragonFlightCandidate, world: any DragonFlightWorld
    ) -> Bool {
        guard let flies = waitingFlights.removeValue(forKey: candidate.key) else { return false }
        guard
            flies, !candidate.isDead, flights[candidate.key] == nil,
            let hold = world.holdForFlight(candidate.key)
        else { return true }
        flights[candidate.key] = DragonFlightState(
            feet: hold.feet, yaw: hold.yaw, phase: .cruising
        )
        dueCruises.insert(candidate.key)
        show(candidate.key, world: world)
        return true
    }
}
