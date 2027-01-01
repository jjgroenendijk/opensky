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
    /// Walks that wait for their path request, or whose dragon is not down yet, by actor.
    var waiting: [ReferenceKey: PackagePendingMove] = [:]
    /// Where each flying actor's package sends it.
    var flights: [ReferenceKey: PackageFlight] = [:]
    /// The gait a running step asked for, which overrides the package's preferred speed.
    var paces: [ReferenceKey: PackagePace] = [:]
    /// The points of the newest walk of each actor.
    private var walks: [ReferenceKey: [SIMD3<Float>]] = [:]
    /// The walks that something other than the package stopped, such as the end of a fight.
    private var halted: [ReferenceKey: [SIMD3<Float>]] = [:]
    /// The furniture entry each actor's newest walk leads to.
    private var entries: [ReferenceKey: (seat: PackageSeat, entry: FurnitureEntry)] = [:]
    private var nextTicket = 0
    /// How many grabs the packages asked for.
    var grabs = 0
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
        endWalk(of: actor)
        paces[actor] = nil
        entries[actor] = nil
    }

    /// The entry into `seat` that the actor walked to; nil when it walked to the seat itself.
    func entry(of actor: ReferenceKey, into seat: PackageSeat) -> FurnitureEntry? {
        entries[actor].flatMap { $0.seat == seat ? $0.entry : nil }
    }

    /// The package itself wants no walk any more.
    func endWalk(of actor: ReferenceKey) {
        waiting[actor] = nil
        noteEnd(of: actor)
    }

    /// The walk arrived or gave up, so there is none to go on with.
    func noteEnd(of actor: ReferenceKey) {
        walks[actor] = nil
        halted[actor] = nil
    }

    /// A fight can stop its own walks many times after it stopped the package's.
    func noteHalt(of actor: ReferenceKey) {
        guard let points = walks.removeValue(forKey: actor) else { return }
        halted[actor] = points
    }

    /// True while the package's walk waits for its turn, so a walk that ends now is not its own.
    func isInterrupted(_ actor: ReferenceKey) -> Bool {
        halted[actor] != nil
    }

    /// The step goes on at the same place and plans a new path
    /// (docs/skyrim/ai/package-schedules.md#when-to-pick-again).
    func walkOn(_ actor: ReferenceKey) {
        guard let points = halted.removeValue(forKey: actor), waiting[actor] == nil else { return }
        queue(actor, along: points)
    }

    func drop(_ actor: ReferenceKey) {
        waiting.removeValue(forKey: actor)
        flights.removeValue(forKey: actor)
    }

    /// The waiting walks in the order they ask again: scene and alias walks first, then
    /// the others in the order they asked, so no actor waits for ever.
    func queue(held: (ReferenceKey) -> Bool) -> [(actor: ReferenceKey, points: [SIMD3<Float>])] {
        waiting.sorted { lhs, rhs in
            let left = held(lhs.key)
            let right = held(rhs.key)
            return left == right ? lhs.value.ticket < rhs.value.ticket : left
        }
        .map { ($0.key, $0.value.points) }
    }

    func queue(_ actor: ReferenceKey, along points: [SIMD3<Float>]) {
        let ticket = waiting[actor]?.ticket ?? nextTicket
        nextTicket = max(nextTicket, ticket + 1)
        waiting[actor] = PackagePendingMove(points: points, ticket: ticket)
    }

    /// A move over the frame's request limit waits in the queue. `points` ends at the goal; the
    /// points before it are the markers of a static-pathing walk.
    func request(
        _ actor: ReferenceKey, along points: [SIMD3<Float>],
        execution: PackageOverrideExecution?, walker: ReferenceKey
    ) {
        guard let point = points.last else { return }
        if world?.packageActorFlies(actor) == true, fly(actor, along: points, for: execution) {
            return
        }
        guard !grabsWithoutWings(actor, execution) else { return }
        turnedAway = turnedAway || requestsLeft <= 0
        halted[actor] = nil
        walks[actor] = points
        let goal = walker == actor
            ? seatGoal(of: actor, at: point, for: execution) : FurnitureEntryChoice.noIdle
        guard goal != .loading else { return queue(actor, along: points) }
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
            move.limits.ignoredActor = machine.approachedActor
            move.limits.goalFacing = machine.goalFacing
            move.limits.flight = machine.flight
        }
        if case let .chosen(entry) = goal {
            move.lead(to: entry)
        }
        let result = world.map { world in
            requestsLeft > 0 ? world.movePackageActor(move) : .busy
        }
        if result == .busy {
            queue(actor, along: points)
        } else {
            waiting[actor] = nil
            requestsLeft -= 1
        }
        if result == .failed || result == nil {
            settled(actor, .giveUp)
        }
    }
}

extension PackageMovement {
    /// Chooses the entry of a walk to furniture, while the frame still allows a path.
    private func seatGoal(
        of actor: ReferenceKey, at point: SIMD3<Float>, for execution: PackageOverrideExecution?
    ) -> FurnitureEntryChoice {
        entries[actor] = nil
        guard
            requestsLeft > 0, let world, let execution, let leaf = execution.runner.mover,
            let seat = execution.seat(of: leaf), seat.seat.root == point
        else { return .noIdle }
        let choice = world.packageSeatEntry(actor, into: seat)
        if case let .chosen(entry) = choice {
            entries[actor] = (seat, entry)
        }
        return choice
    }
}

nonisolated extension PackageMove {
    /// Ends the walk on the entry point itself, the way its clip starts.
    fileprivate mutating func lead(to entry: FurnitureEntry) {
        point = entry.pose.root
        goalRadius = .units(FurnitureArrival.entryRadius)
        asksFacing = true
        limits.goalFacing = SIMD2(heading: entry.pose.heading)
        limits.endsExactly = true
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
    /// How far an actor flees outside combat.
    let flight: FlightDistances
    /// The fast walk and jog speeds between walk and run.
    let speeds: MovementSpeedSettings
    /// The arrival radius and facing angle of a walk to furniture.
    let furnitureArrival: FurnitureArrivalSettings

    init(_ data: PackageSessionData?) {
        guardWarnings = data?.guardWarnings ?? .vanilla
        sandbox = data?.sandboxSettings ?? .vanilla
        bump = data?.bumpSettings ?? .vanilla
        follow = data?.followSettings ?? .vanilla
        flight = data?.flightDistances ?? .vanilla
        speeds = data?.movementSpeeds ?? .vanilla
        furnitureArrival = data?.furnitureArrival ?? .vanilla
    }
}
