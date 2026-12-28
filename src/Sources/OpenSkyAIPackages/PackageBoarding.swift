// How a loaded actor gets on its horse when a step of its package asks for a path: it walks
// to the horse, turns, and plays the mount clip
// (docs/skyrim/world/npc-riding.md#when-a-step-wants-a-path).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// The point beside a mount that an actor walks to before it gets on.
nonisolated public struct PackageMountPlace: Equatable, Sendable {
    public let mount: ReferenceKey
    public let point: SIMD3<Float>
    /// Along the mount's body, so the walk goes round it.
    public let zones: [NavigationAvoidZone]

    public init(mount: ReferenceKey, point: SIMD3<Float>, zones: [NavigationAvoidZone] = []) {
        self.mount = mount
        self.point = point
        self.zones = zones
    }

    /// One zone at the mount's `feet`, and one towards each end of a body that is longer than
    /// wide. `boxSize` is the width and length of its box.
    public static func zones(
        at feet: SIMD3<Float>, heading: Float, boxSize: SIMD2<Float>
    ) -> [NavigationAvoidZone] {
        let size = simd_max(boxSize, SIMD2(repeating: 2 * NPCActorAvoidance.minimumHalfSize))
        let reach = (size.y - size.x) / 2
        let forward = SIMD3(sin(heading), cos(heading), 0)
        return (reach > 0 ? [0, reach, -reach] : [0]).map { offset in
            NavigationAvoidZone(
                center: feet + forward * offset, radius: size.x, cost: size.x, isHard: true
            )
        }
    }
}

/// An actor on its way into the saddle. The mount is its own only from the clip on.
nonisolated struct PackageBoarding: Equatable {
    enum Step: Equatable {
        /// The walk is not asked for yet, or something stopped it.
        case waiting
        case walking
        case turning
        /// It stands on the place: its weapon goes away, then the clip plays.
        case mounting
    }

    let place: PackageMountPlace
    var step = Step.waiting
    var seconds: Float = 0

    /// `fAIMarkerDestinationRadius`, measured flat.
    static let arrivalRadius: Float = 50
    /// The walk ends facing north, however the mount stands.
    static let heading: Float = 0
    /// How long nobody else can take the mount.
    static let markSeconds: Float = 8
}

extension PackageCoordinator {
    /// The mounts that another actor is getting on.
    var claimedMounts: Set<ReferenceKey> {
        Set(boardings.values.filter { $0.seconds < PackageBoarding.markSeconds }.map(\.place.mount))
    }

    /// Runs the test for the actor's horse. True when the actor now walks to it, so the walk of
    /// its package waits. An actor with no body is in the saddle at once.
    func startsBoarding(_ actor: ReferenceKey) -> Bool {
        guard
            let world, let execution = executions[actor], execution.ridesHorse,
            !execution.patrolsStatically, mounts[actor] == nil, !losesBoarding(actor)
        else { return false }
        let claimed = claimedMounts
        guard let place = world.packageMountPlace(for: actor, claimed: claimed) else {
            if let mount = world.mountPackageActor(actor, claimed: claimed) {
                take(mount, for: actor)
            }
            return false
        }
        movement.endWalk(of: actor)
        world.stopPackageActor(place.mount)
        boardings[actor] = PackageBoarding(place: place)
        advanceBoarding(of: actor, by: 0)
        return true
    }

    /// One update of an actor on its way into the saddle. Another package does not end the
    /// way; without any, such as in a conversation, no new walk starts.
    func advanceBoarding(of actor: ReferenceKey, by delta: Float) {
        guard let world, let step = boardings[actor]?.step else { return }
        boardings[actor]?.seconds += delta
        guard mounts[actor] != nil || !losesBoarding(actor) else { return leaveBoarding(actor) }
        guard !isFallen(actor) || step == .mounting else { return }
        switch step {
        case .waiting:
            if executions[actor] != nil {
                walkToMount(actor)
            }
        case .walking: break
        case .turning:
            let arrival = settings.furnitureArrival
            let left = world.turnPackageActor(
                actor, toHeading: PackageBoarding.heading, within: arrival.angleToleranceRadians
            )
            if FurnitureArrival.mayEnter(remainingTurn: left, settings: arrival) {
                mount(actor)
            }
        case .mounting: settleMounting(actor)
        }
    }

    /// The walk to the mount ended. True when it was one.
    func boardingSettled(_ actor: ReferenceKey, reason: NPCMovementSettleReason) -> Bool {
        guard boardings[actor]?.step == .walking else { return false }
        switch reason {
        case .arrival:
            boardings[actor]?.step = .turning
            advanceBoarding(of: actor, by: 0)
        // The actor is put on the place, from any distance.
        case .giveUp: mount(actor)
        default: boardings[actor]?.step = .waiting
        }
        return true
    }

    /// The actor stays on foot. A clip that plays goes on.
    func leaveBoarding(_ actor: ReferenceKey) {
        guard mounts[actor] == nil, let boarding = boardings.removeValue(forKey: actor) else {
            return
        }
        if boarding.step == .mounting {
            world?.dismountPackageActor(actor, atOnce: true)
        } else {
            world?.stopPackageActor(actor)
        }
    }

    func take(_ mount: ReferenceKey, for rider: ReferenceKey) {
        guard mounts[rider] == nil else { return }
        mounts[rider] = mount
        hold(mount)
    }

    private func losesBoarding(_ actor: ReferenceKey) -> Bool {
        switch world?.packageActorActivity(actor) {
        case .dead: true
        case .fighting: !ignoresCombat(actor)
        default: false
        }
    }

    private func walkToMount(_ actor: ReferenceKey) {
        guard let world, let place = boardings[actor]?.place else { return }
        if
            let feet = world.packageActorPosition(actor),
            simd_distance(SIMD2(feet.x, feet.y), SIMD2(place.point.x, place.point.y))
            <= PackageBoarding.arrivalRadius
        {
            return mount(actor)
        }
        let execution = executions[actor]
        var move = PackageMove(
            actor, to: place.point, gait: execution?.gait, walkRunBlend: execution?.walkRunBlend
        )
        move.goalRadius = .units(PackageBoarding.arrivalRadius)
        move.asksFacing = true
        move.limits = WalkLimits(ignoring: place.mount)
        move.limits.zones = place.zones
        move.limits.allowsPartial = false
        move.limits.goalFacing = SIMD2(heading: PackageBoarding.heading)
        switch world.movePackageActor(move) {
        case .started: boardings[actor]?.step = .walking
        case .busy: break
        case .failed: mount(actor)
        }
    }

    private func mount(_ actor: ReferenceKey) {
        guard let world, let place = boardings[actor]?.place else { return }
        boardings[actor]?.step = .mounting
        world.stopPackageActor(actor)
        world.boardPackageActor(actor, at: place)
    }

    /// A clip that could not start, or a mount that somebody else took, leaves the actor on
    /// foot, and its waiting walk runs the test again.
    private func settleMounting(_ actor: ReferenceKey) {
        guard let world, let mount = boardings[actor]?.place.mount else { return }
        switch world.packageRide(of: actor) {
        case .gettingReady: break
        case .gettingOn: take(mount, for: actor)
        case .riding, .gettingOff:
            take(mount, for: actor)
            boardings[actor] = nil
            if let execution = executions[actor] {
                updateMount(actor, for: execution)
            }
        case .over:
            boardings[actor] = nil
            if let mount = mounts.removeValue(forKey: actor) {
                pickAgain(mount: mount)
            }
        }
    }
}
