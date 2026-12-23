// The walks and flights a package asks for: the queue of walks that wait for a free mover
// slot, the place each flying actor's package sends it, and the gait a follower keeps.
// See docs/skyrim/ai/package-schedules.md and docs/skyrim/world/dragon-flight.md.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// A gait, and the step of the procedure tree that asked for it.
nonisolated struct PackagePace: Equatable, Sendable {
    let gait: LocomotionGait
    let leaf: Int
}

/// The movement part of `PackageCoordinator`. It holds the world, not the coordinator;
/// a walk that ends at once reports through `settled`.
final class PackageMovement {
    weak let world: (any PackageWorld)?
    /// Walks that found no free mover slot, by actor.
    var waiting: [ReferenceKey: PackagePendingMove] = [:]
    /// Where each flying actor's package sends it.
    var flights: [ReferenceKey: PackageFlight] = [:]
    /// The gait a running step asked for, which overrides the package's preferred speed.
    var paces: [ReferenceKey: PackagePace] = [:]
    private var nextTicket = 0
    /// How many paths the packages may still ask for in this frame
    /// (docs/skyrim/ai/package-schedules.md#a-walk-whose-path-fails).
    private var requestLimit = PackageMovement.leastRequests
    private var requestsLeft = PackageMovement.leastRequests
    private var turnedAway = false
    private static let leastRequests = 2
    /// A walk that failed, or a flight that is there already.
    var settled: (ReferenceKey, NPCMovementSettleReason) -> Void = { _, _ in }

    /// Flat distance from a perch within which a walk ends on the perch itself.
    static let perchReach: Float = 1536

    init(world: (any PackageWorld)?) {
        self.world = world
    }

    /// A frame that turned a request away lets one more pass in the next.
    func beginFrame() {
        requestLimit = turnedAway ? requestLimit + 1 : Self.leastRequests
        requestsLeft = requestLimit
        turnedAway = false
    }

    /// A pace ends when another step of the package walks the actor.
    func endPace(of actor: ReferenceKey, besides leaf: Int) {
        if paces[actor]?.leaf != leaf {
            paces[actor] = nil
        }
    }

    func forget(_ actor: ReferenceKey) {
        waiting[actor] = nil
        paces[actor] = nil
    }

    func drop(_ actor: ReferenceKey) {
        waiting.removeValue(forKey: actor)
        flights.removeValue(forKey: actor)
    }

    /// The waiting walks in the order they get a slot: scene and alias walks first, then
    /// the others in the order they asked, so no actor waits for ever.
    func queue(held: (ReferenceKey) -> Bool) -> [(actor: ReferenceKey, points: [SIMD3<Float>])] {
        waiting.sorted { lhs, rhs in
            let left = held(lhs.key)
            let right = held(rhs.key)
            return left == right ? lhs.value.ticket < rhs.value.ticket : left
        }
        .map { ($0.key, $0.value.points) }
    }

    /// A move that finds every mover slot taken waits in the queue. The room check comes
    /// first, because a refused move would still pay for its path search. `points` ends at
    /// the goal; the points before it are the markers of a static-pathing walk.
    func request(
        _ actor: ReferenceKey, along points: [SIMD3<Float>],
        execution: PackageOverrideExecution?, walker: ReferenceKey
    ) {
        guard let point = points.last else { return }
        if world?.packageActorFlies(actor) == true {
            requestFlight(actor, to: points.first ?? point, execution: execution)
            flights[actor]?.ahead = points.dropFirst().map { Self.target(at: $0, of: execution) }
            return
        }
        turnedAway = turnedAway || requestsLeft <= 0
        var move = PackageMove(
            walker, to: point,
            direct: execution?.isDirect ?? false,
            via: Array(points.dropLast()),
            gait: paces[actor]?.gait ?? execution?.gait,
            walkRunBlend: paces[actor] == nil ? execution?.walkRunBlend : nil
        )
        if
            let runner = execution?.runner, let node = runner.mover,
            let machine = runner.running[node]?.machine, machine.lastGoal == point
        {
            move.goalRadius = machine.goalRadius
            move.asksFacing = machine.asksFacing
        }
        let result = world.map { world in
            requestsLeft > 0 && world.packageMoverHasRoom(for: walker)
                ? world.movePackageActor(move) : .busy
        }
        if result == .busy {
            let ticket = waiting[actor]?.ticket ?? nextTicket
            nextTicket = max(nextTicket, ticket + 1)
            waiting[actor] = PackagePendingMove(points: points, ticket: ticket)
        } else {
            waiting[actor] = nil
            requestsLeft -= 1
        }
        if result == .failed || result == nil {
            settled(actor, .giveUp)
        }
    }

    /// A sit procedure flies to its seat's furniture; any other walk to its point. A
    /// perched dragon whose next walk ends by its perch, as a shout from the tower,
    /// stays perched and has arrived at once.
    private func requestFlight(
        _ actor: ReferenceKey, to point: SIMD3<Float>, execution: PackageOverrideExecution?
    ) {
        let seat = execution?.runner.running.values.lazy.compactMap(\.setup.seat).first
        if
            seat == nil, let current = flights[actor], current.arrived,
            let perch = current.perchFeet,
            simd_length(SIMD2(point.x - perch.x, point.y - perch.y)) < Self.perchReach
        {
            settled(actor, .arrival)
            return
        }
        flights[actor] = PackageFlight(
            target: seat.map { .perch($0.furniture) } ?? Self.target(at: point, of: execution),
            perchFeet: seat?.seat.root
        )
    }

    /// A patrol's Sky Marker is flown to; any other point is circled.
    private static func target(
        at point: SIMD3<Float>, of execution: PackageOverrideExecution?
    ) -> PackageFlightTarget {
        let patrols = (execution?.runner.running.values.map(\.setup.setup) ?? [])
            .filter { $0.kind == .patrol }
        for patrol in patrols {
            if let marker = patrol.skyMarkers.first(where: { $0.point == point }) {
                return .skyMarker(marker, radius: patrol.radius)
            }
        }
        return .point(point)
    }

    /// True the first time the flight reaches its target.
    func arrive(_ actor: ReferenceKey) -> Bool {
        guard flights[actor]?.arrived == false else { return false }
        if let next = flights[actor]?.ahead.first {
            flights[actor]?.ahead.removeFirst()
            flights[actor]?.target = next
            return false
        }
        flights[actor]?.arrived = true
        return true
    }
}

/// The game settings the package procedures read.
struct PackageSettings {
    /// The Guard procedure's warnings.
    let guardWarnings: AggroWarningSettings
    let sandbox: SandboxSettings
    /// How a bumped NPC steps aside.
    let bump: BumpReactionSettings
    /// Follower spacing and slowdown.
    let follow: FollowSettings
    /// The fast walk and jog speeds between walk and run.
    let speeds: MovementSpeedSettings
    /// The arrival radius and facing angle of a walk to furniture.
    let furnitureArrival: FurnitureArrivalSettings

    init(_ data: PackageSessionData?) {
        guardWarnings = data?.guardWarnings ?? .vanilla
        sandbox = data?.sandboxSettings ?? .vanilla
        bump = data?.bumpSettings ?? .vanilla
        follow = data?.followSettings ?? .vanilla
        speeds = data?.movementSpeeds ?? .vanilla
        furnitureArrival = data?.furnitureArrival ?? .vanilla
    }
}
