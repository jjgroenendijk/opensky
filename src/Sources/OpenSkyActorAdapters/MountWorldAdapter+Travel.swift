// Carries out `MountTravelRule` in the session: the ride pauses, the horses move, and the ride
// goes on once the mount is loaded where the player arrived.

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What the travel of mounts reads besides `MountWorldHost`.
@MainActor
public protocol MountTravelHost: AnyObject, SendableMetatype {
    var actorRecords: (any ActorRecordsPort)? { get }
    var crime: any CrimePort { get }
    var runtimeStateWorld: any RuntimeStateWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

extension MountWorldAdapter {
    /// How far above the arrival point a dragon in the air arrives.
    static let dragonArrivalHeight: Float = 1000

    public func takeMountsAlong(on trip: MountTrip) {
        let reads = MountTravelReads(game: travelHost)
        let vehicles = game.vehicleWorld.vehicles
        if let last = vehicles.playersLastMount, !reads.isUsable(last) {
            vehicles.resumeLastMount(nil)
        }
        let ride = ridePlaced(for: trip)
        let marker = reads.horseMarker(
            at: .exterior(CellCoordinate(containing: trip.position)), worldspace: trip.worldspace
        )
        var facts = MountTravelFacts(
            start: game.streamer.isInterior ? nil : game.streamer.worldspaceEditorID,
            destination: trip.worldspace, hasHorseMarker: marker != nil
        )
        facts.riddenMount = ride?.ride.carrier ?? riddenMount
        facts.lastHorse = vehicles.playersLastMount
        facts.lastHorseWorldspace = facts.lastHorse.flatMap(reads.worldspace)
        let plan = MountTravelRule.plan(facts)
        if plan.ridesOn, let ride {
            pause(ride, on: trip)
        } else {
            waitingRide = nil
            fallOff()
        }
        guard let move = plan.horseMove else { return }
        switch move.place {
        case .marker: reads.move(move.horse, to: marker)
        case .beside:
            reads.move(move.horse, to: MountPlace(
                position: MountTravelRule.placeBeside(trip.position, heading: trip.heading),
                heading: trip.heading, worldspace: trip.worldspace
            ))
        }
    }

    public func sendLastHorseToMarker() {
        let reads = MountTravelReads(game: travelHost)
        guard
            let horse = game.vehicleWorld.vehicles.playersLastMount, reads.isUsable(horse),
            let left = game.streamer.currentCellLocation
        else { return }
        reads.move(
            horse, to: reads.horseMarker(at: left, worldspace: game.streamer.worldspaceEditorID)
        )
    }

    public func leaveMountForArrest() {
        waitingRide = nil
        fallOff()
        sendLastHorseToMarker()
    }

    public var canDragonTravel: Bool {
        mounts.drive?.flight?.phase.isFlying == true && !dragonRiding.isMountInjured
    }

    /// The ride of a seated player and where its mount arrives. Nil on foot.
    private func ridePlaced(for trip: MountTrip) -> (ride: SavedRide, place: MountPlace)? {
        guard
            var ride = mounts.savedRide() ?? waitingRide, ride.seat == .saddle,
            ride.carrier != nil
        else { return nil }
        var place = MountPlace(
            position: trip.position, heading: trip.heading, worldspace: trip.worldspace
        )
        if ride.dragon?.flies == true {
            ride.dragon?.orbitMarker = trip.position
            if trip.isFromMap {
                place.position.z += Self.dragonArrivalHeight
                place.heading = mounts.drive.map { NPCYawMath.heading(fromYaw: $0.heading) }
                    ?? place.heading
            }
        }
        ride.lastMount = game.vehicleWorld.vehicles.playersLastMount
        return (ride, place)
    }

    /// The cell the mount stands in may leave before the arrival cell is there, so the ride waits
    /// as the ride of a loaded save does.
    private func pause(_ ride: (ride: SavedRide, place: MountPlace), on trip: MountTrip) {
        guard let mount = ride.ride.carrier else { return }
        if mounts.reset() != nil {
            _ = game.combat.loop?.stopCombat(mount)
            game.streamer.releaseRiddenActor(mount)
            game.actorGraphWorld.graphs.giveBack(mount)
            game.vehicleWorld.detach(.player)
            game.gameSession?.playerSeat = nil
            game.gameSession?.locomotion.restartGraphs()
        }
        waitingRide = ride.ride
        waitingArrival = trip
        MountTravelReads(game: travelHost).move(mount, to: ride.place)
    }

    /// The mount of a trip stands in the cell the player arrived in.
    func hasArrived(_ mount: ReferenceKey) -> Bool {
        guard let trip = waitingArrival else { return true }
        let streamer = game.streamer
        return !streamer.isInterior && streamer.worldspaceEditorID == trip.worldspace
            && streamer.cellLocation(of: mount)
            == .exterior(CellCoordinate(containing: trip.position))
    }
}

/// Where a horse goes, always outdoors.
struct MountPlace {
    var position: SIMD3<Float>
    var heading: Float
    var worldspace: String
}

struct MountTravelReads {
    let game: any MountTravelHost

    /// It is alive, and the player may use it.
    func isUsable(_ horse: ReferenceKey) -> Bool {
        game.worldState.component(ActorDeathState.self, for: horse)?.isDead != true
            && !game.crime.ownershipVerdict(on: horse).isTheft
    }

    /// The worldspace `horse` is in, loaded or not; nil in an interior.
    func worldspace(of horse: ReferenceKey) -> String? {
        game.scripts.bridge?.placement(of: horse)?.worldspace
    }

    /// The horse marker of the location `cell` belongs to. Its parent locations do not count.
    func horseMarker(at cell: CellSceneLocation, worldspace: String) -> MountPlace? {
        guard
            let key = game.streamer.placedRecords?.locationKey(at: cell, worldspace: worldspace),
            let location = game.runtimeStateWorld.location(of: key),
            let marker = game.actorRecords?.locationStore?.horseMarker(of: location),
            let placed = game.scripts.bridge?.placement(of: marker),
            let world = placed.worldspace
        else { return nil }
        let transform = placed.state.transform
        return MountPlace(
            position: transform.position, heading: transform.rotation.z, worldspace: world
        )
    }

    /// Moves `horse`, loaded or not. The write comes first, so its walk ends at the new place.
    func move(_ horse: ReferenceKey, to place: MountPlace?) {
        guard let place, let bridge = game.scripts.bridge else { return }
        let cell = CellSceneLocation.exterior(CellCoordinate(containing: place.position))
        let placed = ReferenceTransformOverride(
            position: place.position, rotation: SIMD3(0, 0, place.heading),
            scale: bridge.placement(of: horse)?.state.transform.scale ?? 1
        )
        game.worldState.set(placed, for: horse, in: cell)
        bridge.relocate(horse, to: cell, worldspace: place.worldspace)
        game.streamer.actors.placeMovedActor(horse, at: placed)
    }
}

/// The player's ride of a loaded save, which waits until the mount and both graphs can take it
/// (docs/skyrim/world/riding.md#saving-and-loading).
extension MountWorldAdapter {
    public func savedRide() -> SavedRide? {
        let vehicles = game.vehicleWorld.vehicles
        var ride = mounts.savedRide() ?? waitingRide ?? SavedRide(carrier: nil)
        if ride.carrier == nil, vehicles.core.boardedRiders.contains(.player) {
            ride.carrier = vehicles.core.links[.player]?.carrier
            ride.seat = .vehicle
        }
        ride.lastMount = vehicles.playersLastMount
        return ride == SavedRide(carrier: nil) ? nil : ride
    }

    /// A script's vehicle does not wait: the vehicles take that link themselves.
    public func resumeRide(_ ride: SavedRide?) {
        game.vehicleWorld.vehicles.resumeLastMount(ride?.lastMount)
        waitingRide = ride?.seat == .saddle && ride?.carrier != nil ? ride : nil
    }

    func advanceSavedRide() {
        guard let ride = waitingRide, let mount = ride.carrier else { return }
        guard dragonRidingHost.scripts.bridge?.placement(of: mount) != nil else {
            waitingRide = nil
            return
        }
        guard
            hasArrived(mount), let candidate = mountCandidate(mount),
            let saddle = candidates.saddleBone(of: mount),
            !game.actorGraphWorld.graphs.isStarting(mount)
        else { return }
        guard !candidate.isDead else {
            waitingRide = nil
            return
        }
        guard
            let commands = mounts.resume(
                ride, on: candidate.kind, saddleBone: saddle,
                isStolen: candidate.ownership == .other
            )
        else { return }
        waitingRide = nil
        run(commands)
    }
}
