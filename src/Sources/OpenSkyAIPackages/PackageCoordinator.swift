// The shell of the package domain: keeps the package selector's actors in step
// with the resident ACHRs and advances it on the game clock. The selection
// rules live in `ActorPackageRuntime`. See docs/opensky/core/coordinators.md.

public import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// What the package coordinator reads from the session.
@MainActor
public protocol PackageWorld: AnyObject {
    /// Nil when no cell is streamed or no renderer runs.
    func packageResidents() -> [RuntimeReferenceEntry]?
    /// The resident actor's leveled roll, which picks its template's packages.
    func packageLeveledRoll(of actor: ReferenceKey, base: FormID) -> LeveledRoll?
    /// Nil when no renderer runs.
    var packageClock: GameClock? { get }
    /// The live quest, actor, detection and reference state one selection reads.
    func packageConditionContext(clock: GameClock) -> ConditionContext
    /// Where the actor stands now. Nil when it is not loaded.
    func packageActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>?
    /// An actor that walked into another loaded cell is in neither until that cell is built
    /// with it.
    func packageActorAwaitsRebuild(_ actor: ReferenceKey) -> Bool
    /// The Energy of the actor's record, a whole number. Nil when it is not known.
    func packageActorEnergy(_ actor: ReferenceKey) -> Float?
    /// The interior or the worldspace the actor stands in. Nil when it is not known.
    func packageActorSpace(_ actor: ReferenceKey) -> SceneSpace?
    /// The player and each loaded actor that is up, in the order a guard looks through them.
    func packageGuardCandidates() -> [GuardCandidate]
    /// Those of `candidates` a guard would warn if they came near.
    func packageGuardSuspects(
        of actor: ReferenceKey, matching query: GuardSuspectQuery,
        among candidates: [GuardCandidate]
    ) -> [GuardSuspect]
    /// Turns a guard to the intruder it warns, and tells whether it faces it closely enough
    /// for its line.
    func packageActorTurnsToWarn(_ actor: ReferenceKey, intruder: ReferenceKey) -> Bool
    /// Whether the actor is dead, knocked down, paralysed, or unconscious.
    func packageActorIsDown(_ actor: ReferenceKey) -> Bool
    /// What a guard knows of its intruder.
    func packageActorAwareness(
        of actor: ReferenceKey, toward target: ReferenceKey
    ) -> AggroAwareness
    /// The loaded load doors, for an actor that flees outside combat.
    func packageFlightDoors(for actor: ReferenceKey) -> [FlightDoor]
    /// Nil when `threat` is dead, disabled, or gone.
    func packageFlightThreat(
        _ threat: ReferenceKey, of actor: ReferenceKey
    ) -> FlightThreatSense?
    func packageActorIsHostileToPlayer(_ actor: ReferenceKey) -> Bool
    /// What the actor knows of another actor by its own detection.
    func packageSight(of actor: ReferenceKey, toward target: ReferenceKey) -> PackageSight
    /// The radius of the actor's body, by the longer flat side of its bounds.
    func packageActorRadius(_ actor: ReferenceKey) -> Float
    /// How the actor moves now: sprint and sneak make a follower match it.
    func packageActorGait(_ actor: ReferenceKey) -> LocomotionGait?
    /// The world point a package location names, or nil when OpenSky cannot place it.
    func packagePlace(
        of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
    ) -> PackagePlace?
    /// What the reference of a package place is.
    func packageReferenceKind(_ reference: ReferenceKey) -> PackagePlaceReference.Kind
    /// What a light or a map marker adds to the reach of an Activate.
    func packageExtraReach(of reference: ReferenceKey) -> Float
    /// A named reference as an entry of an object list.
    func packageFind(of reference: ReferenceKey, actor: ReferenceKey) -> PackageFind
    /// Sends the actor's activate action at `target` to its animation.
    func packageActorPlaysActivate(_ actor: ReferenceKey, at target: ReferenceKey)
    /// The next reference along the link without a keyword. Nil at the end of the chain.
    func packageNextPlace(after reference: ReferenceKey) -> PackagePlaceStep?
    func movePackageActor(_ move: PackageMove) -> PackageMoveResult
    /// The packages each filled quest alias adds to its actor.
    func packageAliasStacks() -> [ReferenceKey: [PackageAliasStack]]
    /// The points a patrol walks, from its start marker along the linked references.
    func packagePatrolPath(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SIMD3<Float>]?
    /// The Sky Markers among those points.
    func packageSkyMarkers(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SkyMarker]
    /// What the markers at those points ask of the walk to them.
    func packagePatrolMarkers(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [PatrolMarker]
    /// Whether `reference` is a heading marker or an idle marker.
    func packageHasEndHeading(_ reference: ReferenceKey) -> Bool
    /// A free seat of the furniture, one of `animation` first, or nil when it has none
    /// or is not loaded.
    func packageSeat(
        in furniture: ReferenceKey, actor: ReferenceKey, animation: UInt16
    ) -> PackageSeat?
    /// The free seats and idle markers in a sandbox's area that the actor may use.
    func packageSandboxOffers(for actor: ReferenceKey, in request: SandboxSeatRequest)
        -> [SandboxOffer]
    /// Reserves one offered seat for the actor.
    func packageSandboxSeat(for actor: ReferenceKey, in furniture: ReferenceKey, index: Int)
        -> PackageSeat?
    /// The entry a walk to `seat` leads to. It is chosen anew for each path
    /// (docs/skyrim/world/furniture.md#arriving-at-the-seat).
    func packageSeatEntry(_ actor: ReferenceKey, into seat: PackageSeat) -> FurnitureEntryChoice
    /// The actor sits down in `seat`.
    /// With `instantly` the actor is in its seat at once, with no entry clip.
    func seatPackageActor(_ actor: ReferenceKey, in seat: PackageSeat, instantly: Bool)
    /// Turns a standing actor to `heading` and returns the turn still left, in radians.
    /// Nil when the actor cannot turn.
    func turnPackageActor(
        _ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float
    ) -> Float?
    /// The actor leaves `seat`, or nil when it never sat, and frees every seat it reserved.
    func unseatPackageActor(_ actor: ReferenceKey, from seat: PackageSeat?)
    /// The seat the actor sits in now; nil while it stands or gets up.
    func packageActorSeat(_ actor: ReferenceKey) -> PackageSeat?
    /// True once the actor sits, after its entry clip.
    func packageActorIsSeated(_ actor: ReferenceKey) -> Bool
    /// What became of the seat or marker a sandboxing actor got up from.
    func packagePlaceLeft(_ place: SandboxHeldPlace, by actor: ReferenceKey) -> SandboxPlaceHold
    /// The actor asks for the idle of eating `meal` where it is. The inventory stays as it is.
    func packageActorEats(_ actor: ReferenceKey, _ meal: PackageMeal) -> SandboxMealIdle
    /// The actor uses up the first item of its inventory that matches.
    func packageActorTakesFood(_ actor: ReferenceKey, _ food: Package.Target) -> PackageFoodTake
    /// A held package started, finished, or was left. Its fragments run here.
    func packageProcedure(_ event: PackageScriptEvent)
    /// Seats `rider` on its horse and returns the horse, or nil when it may not get on one.
    /// Other actors get on the `claimed` mounts.
    func mountPackageActor(
        _ rider: ReferenceKey, claimed: Set<ReferenceKey>
    ) -> ReferenceKey?
    /// Seats the rider of a loaded save on its mount. False when the mount is gone or dead.
    func seatPackageActor(_ rider: ReferenceKey, onSaved mount: ReferenceKey) -> Bool
    /// Where `rider` gets on its horse, or nil when it may not, or has no body.
    func packageMountPlace(
        for rider: ReferenceKey, claimed: Set<ReferenceKey>
    ) -> PackageMountPlace?
    /// `rider` stands on `place`, puts its weapon away, and plays the mount clip.
    func boardPackageActor(_ rider: ReferenceKey, at place: PackageMountPlace)
    /// `rider` starts to get off its mount, or is off it `atOnce`.
    func dismountPackageActor(_ rider: ReferenceKey, atOnce: Bool)
    /// How far the ride of an actor that `mountPackageActor` seated is.
    func packageRide(of rider: ReferenceKey) -> PackageRide
    /// True after `SetPlayerAIDriven(true)`: scene and alias packages move the player.
    var packageDrivesPlayer: Bool { get }
    /// The reference a target input names, or nil when OpenSky cannot find it.
    func packageReference(
        _ target: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> ReferenceKey?
    /// Does one act of a procedure, such as locking doors or casting a spell.
    func packageAction(_ action: PackageAction, actor: ReferenceKey) -> PackageActionResult
    /// The actor stops walking where it is.
    func stopPackageActor(_ actor: ReferenceKey)
    /// What keeps the actor from running its own package now, such as a fight.
    func packageActorActivity(_ actor: ReferenceKey) -> PackageActorActivity
    /// True from a knockdown or a paralysis to the end of the get-up clip.
    func packageActorLies(_ actor: ReferenceKey) -> Bool
    /// The code-driven behaviour each actor is in, which picks an override package list.
    /// One call for all, so the world scans its actors once.
    func packageSituations(of actors: [ReferenceKey]) -> [ReferenceKey: PackageSituation]
    /// True while the idle runtime holds an idle marker for the actor.
    func packageActorHoldsIdleMarker(_ actor: ReferenceKey) -> Bool
    /// True for an actor that flies where its package sends it, such as a dragon.
    func packageActorFlies(_ actor: ReferenceKey) -> Bool
    func packageActorFlightPhase(_ actor: ReferenceKey) -> DragonFlightPhase
    /// A FlightGrab cannot have this target: it is missing, disabled, dead, or in the essential
    /// down state.
    func packageGrabTargetIsLost(_ target: ReferenceKey) -> Bool
    func packageIsSkyMarker(_ reference: ReferenceKey) -> Bool
    /// A sandbox activity's time ran out, so the actor lets go of its idle marker.
    func packageSandboxActivityEnded(_ activity: SandboxActivity, actor: ReferenceKey)
    /// The cell the actor stands in, when the actor owns it: the owner is its own `NPC_`
    /// base, or a faction in which it has the needed rank.
    func packageOwnedCell(of actor: ReferenceKey) -> CellSceneLocation?
    func isPackageCellLoaded(_ cell: CellSceneLocation) -> Bool
    /// The actor crouches or stands up, whether it moves or not.
    func setPackageActorSneaking(_ actor: ReferenceKey, sneaks: Bool)
}

/// Which actors to drop from and add to the selector after a residency change.
nonisolated public struct PackageReconcile: Equatable, Sendable {
    public let departed: [ReferenceKey]
    /// Sorted by key, so registration order is deterministic.
    public let arrived: [PackageArrival]
}

nonisolated public struct PackageArrival: Equatable, Sendable {
    public let actor: ReferenceKey
    public let base: FormID
}

nonisolated public enum PackageCore {
    /// An actor whose base changed counts as arrived, so it re-registers.
    public static func reconcile(
        registered: [ReferenceKey: FormID],
        residents: [ReferenceKey: FormID]
    ) -> PackageReconcile {
        PackageReconcile(
            departed: registered.keys.filter { residents[$0] == nil }.sorted(),
            arrived: residents.keys.sorted().compactMap { actor in
                guard let base = residents[actor], registered[actor] != base else { return nil }
                return PackageArrival(actor: actor, base: base)
            }
        )
    }
}

/// Owns the package selector. Without game data the runtime stays nil and
/// every call is a no-op.
@MainActor
public final class PackageCoordinator {
    public internal(set) var runtime: ActorPackageRuntime?
    /// Each simulated actor and the base it registered with.
    public private(set) var registeredActors: [ReferenceKey: FormID] = [:]
    /// The procedure of each actor a scene holds.
    public internal(set) var executions: [ReferenceKey: PackageOverrideExecution] = [:]
    /// Each rider's horse, which walks the rider's package for it.
    public internal(set) var mounts: [ReferenceKey: ReferenceKey] = [:]
    /// The riders of `mounts` that are getting off. Rider and mount stand still until then.
    var gettingOff: Set<ReferenceKey> = []
    /// The actors on their way into a saddle.
    var boardings: [ReferenceKey: PackageBoarding] = [:]
    var seatChanges: [ReferenceKey: MountSeatChange] = [:]
    /// The ridden mounts that were unloaded since the last update.
    var lostMounts: Set<ReferenceKey> = []
    let movement: PackageMovement
    let settings: PackageSettings
    public internal(set) var bumps = BumpReactions()
    /// The newest move result per actor, for `state packages`.
    public private(set) var lastMoves: [ReferenceKey: NPCMoveCommandResult] = [:]
    /// Actors a follower command drives; none of their packages runs meanwhile.
    public internal(set) var commandedActors: Set<ReferenceKey> = []
    /// The schedules of the persistent actors no loaded cell holds.
    public let offscreen: OffscreenSchedule
    /// Set by a new game; the next update then places every persistent actor.
    public internal(set) var placementDue = false
    /// Set by a new game until its first actors are loaded.
    var startsNewGame = false
    /// Set by a rest; the next update then picks every package and places the loaded actors.
    var restHasEnded = false
    /// The game seconds of a rest the Low actors still wait for.
    var lowRestDue: Double = 0
    /// The actors whose package keeps them sneaking now, standing or moving.
    public internal(set) var sneakingActors: Set<ReferenceKey> = []
    /// Each actor whose package has weapons unequipped, and the Travel steps that emptied its
    /// hands so far.
    var disarmedTravels: [ReferenceKey: Int] = [:]
    /// The loaded actors whose first package has said whether they take a weapon.
    var armedActors: Set<ReferenceKey> = []

    public func offscreenReadout(for actor: ReferenceKey) -> String? {
        offscreen.readout(for: actor)
    }

    public var processReadout: [String: Double] {
        FrameSteps(host: self).processReadout
    }

    weak let world: (any PackageWorld)?
    let store: PackageStore?
    /// Real seconds until the alias stacks are read again.
    var aliasRefreshSeconds: Float = 0
    /// Actors that keep watching a fight that just ended.
    var spectators = SpectatorMemory()
    private static let aliasRefreshInterval: Float = 1
    /// The `Player` `NPC_` record in `Skyrim.esm`.
    static let playerBase = FormID(0x7)
    /// The actors between two loaded cells, which keep their package.
    var awaitingRebuild: Set<ReferenceKey> = []
    /// The actors that offer services in a cell they own while the player is near.
    var services: [ReferenceKey: OwnedCellService] = [:]
    /// One condition context for every actor in one `advance(by:)`. A context walks every
    /// loaded reference, and a cell of new actors built one per actor in a frame.
    private var frameContext: ConditionContext?
    private var sharesFrameContext = false
    /// Whom every guard looks through in one `advance(by:)`, read once.
    private var frameCandidates: [GuardCandidate]?
    /// How deep each actor is in procedure steps now. An act the world finishes at once
    /// feeds its result back in the same call.
    var stepDepth: [ReferenceKey: Int] = [:]
    /// Results that came back too deep; each reaches its procedure on the next tick.
    var heldSteps: [ReferenceKey: [(event: PackageProcedureEvent, leaf: Int)]] = [:]
    /// Actors at their seat that still turn to its heading.
    var seatTurns: [ReferenceKey: PackageSeat] = [:]
    /// The last attack each running UseWeapon asked for.
    var weaponUses: [ReferenceKey: PackageWeaponUse] = [:]
    /// The HoldPosition each fighting actor ran when its fight began.
    var heldPositions: [ReferenceKey: PackageHeldPosition] = [:]
    /// The steps of each actor whose fight interrupted an Acquire.
    var pausedSteps: [ReferenceKey: PackageOverrideExecution] = [:]
    /// The actors that follow a target their KeepAnEyeOn lost, in the order they started.
    var pursuits: [PackagePursuit] = []
    /// Actors that arrived with the loaded cells and may start on their seat.
    var instantEntries = PackageInstantEntries()
    /// Loaded actors a script enabled again, for the next update.
    var restarts: Set<ReferenceKey> = []
    /// The actors that flee outside combat.
    var escapes: [ReferenceKey: ActorFlight] = [:]
    /// Seats whose package ended while the actor sat in them, for the next package.
    var keptSeats: [ReferenceKey: PackageSeat] = [:]
    /// Where each actor stood when its current package was picked.
    var packageStarts: [ReferenceKey: PackageStart] = [:]

    public init(world: (any PackageWorld)?, data: PackageSessionData?) {
        self.world = world
        store = data?.store
        runtime = data.map {
            ActorPackageRuntime(store: $0.store, conditionFunctions: $0.conditionFunctions)
        }
        settings = PackageSettings(data)
        offscreen = OffscreenSchedule(data: data)
        spectators = SpectatorMemory(settings: settings)
        movement = PackageMovement(world: world)
        movement.settled = { [weak self] actor, reason in
            self?.movementSettled(actor: actor, reason: reason)
        }
    }

    /// A new game puts every persistent actor at the place of its package for the hour
    /// (docs/skyrim/actors/unloaded-actors.md). It waits for the next update, when the hour is
    /// set.
    public func placeActorsAtPackagePlaces() {
        placementDue = true
        startsNewGame = true
    }

    /// Reconciles residency, then evaluates scheduled boundaries. An actor
    /// that leaves residency stops being simulated.
    public func advance(by delta: Float = 0) {
        FrameSteps(host: self).advance(by: delta)
    }

    /// Holds `actor` out of scheduled selection, as a conversation does.
    public func suspend(_ actor: ReferenceKey) {
        runtime?.setSuspended(true, actor: actor)
    }

    /// `actor` stands where it is, as after a conversation, until `endStanding(_:)` or
    /// `evaluate(_:)` (docs/skyrim/dialogue/mode.md#when-the-menu-closes).
    public func stand(_ actor: ReferenceKey) {
        runtime?.stand(actor)
    }

    /// The seconds of `stand(_:)` are over. A no-op when something ended them before.
    public func endStanding(_ actor: ReferenceKey) {
        guard runtime?.isStanding(actor) == true else { return }
        resume(actor)
    }

    /// Lifts the suspension and selects `actor`'s package for the current time
    /// now, because the world moved on while it was held.
    public func resume(_ actor: ReferenceKey) {
        runtime?.setSuspended(false, actor: actor)
        guard
            var runtime,
            let world,
            let clock = world.packageClock,
            registeredActors[actor] != nil
        else { return }
        runtime.forceReevaluate(
            actor: actor,
            clock: clock,
            context: world.packageConditionContext(clock: clock)
        )
        self.runtime = runtime
        goOnWalking(actor)
    }

    /// Picks `actor`'s package again now, as `EvaluatePackage` asks. An actor that only
    /// stands after a conversation goes on.
    public func evaluate(_ actor: ReferenceKey) {
        if runtime?.isStanding(actor) == true {
            runtime?.setSuspended(false, actor: actor)
        }
        guard
            var runtime, let world, let clock = world.packageClock,
            registeredActors[actor] != nil
        else { return }
        runtime.setAliasStacks(
            world.packageAliasStacks(), actors: registeredActors.keys.sorted(), clock: clock
        ) { self.conditionContext(clock: clock) }
        runtime.forceReevaluate(
            actor: actor, clock: clock, context: world.packageConditionContext(clock: clock)
        )
        self.runtime = runtime
        goOnWalking(actor)
    }

    /// The frame's shared context inside `advance(by:)`, else a fresh one.
    func conditionContext(clock: GameClock) -> ConditionContext {
        if let frameContext {
            return frameContext
        }
        let fresh = world?.packageConditionContext(clock: clock) ?? ConditionContext()
        if sharesFrameContext {
            frameContext = fresh
        }
        return fresh
    }

    func guardCandidates() -> [GuardCandidate] {
        if let frameCandidates {
            return frameCandidates
        }
        let fresh = world?.packageGuardCandidates() ?? []
        if sharesFrameContext {
            frameCandidates = fresh
        }
        return fresh
    }

    /// A move the procedure asked for ended.
    public func movementSettled(actor: ReferenceKey, reason: NPCMovementSettleReason) {
        guard !boardingSettled(actor, reason: reason) else { return }
        if escapes[actor] != nil {
            escapes[actor]?.stopped()
            return
        }
        let event: PackageProcedureEvent
        switch reason {
        case .arrival: event = .arrived
        case .giveUp: event = reachedFurniture(actor) ? .arrived : .movementFailed
        default: return noteHalt(of: actor, reason: reason)
        }
        let rider = mounts.first { $0.value == actor }?.key ?? actor
        guard !movement.isInterrupted(rider) else { return }
        movement.noteEnd(of: rider)
        guard
            !commandedActors.contains(rider),
            let mover = executions[rider]?.runner.mover else { return forgetWalks(of: rider) }
        let atMarker = event == .arrived && arrivesAtIdleMarker(rider, leaf: mover)
        step(rider, with: atMarker ? .arrivedAtIdleMarker : event, leaf: mover)
    }
}

extension PackageCoordinator {
    public func recordMove(_ result: NPCMoveCommandResult, for actor: ReferenceKey) {
        lastMoves[actor] = result
    }
}

extension PackageCoordinator {
    /// Advances the packages by one frame and reports the process levels.
    struct FrameSteps {
        let host: PackageCoordinator

        var processReadout: [String: Double] {
            let offscreen = host.offscreen
            let world = host.world
            let timescale = (world as? any OffscreenScheduleWorld)?.offscreenTimescale
                ?? GameClock.defaultTimescale
            return [
                "high": Double(host.registeredActors.count),
                "middleHigh": 0,
                "middleLow": Double(offscreen.count(of: .middleLow)),
                "low": Double(offscreen.count(of: .low)),
                "lowUpdateGameSeconds": OffscreenScheduleCore.updateSeconds(timescale: timescale),
                "lowPassPlace": Double(offscreen.turns[.low]?.place ?? 0),
                "lowPassLength": Double(offscreen.turns[.low]?.waiting.count ?? 0),
                "overBudgetCount": Double(
                    offscreen.turns.values
                        .reduce(0) { $0 + $1.overBudgetCount }
                ),
                "budgetMilliseconds": offscreen.lastBudget
            ]
        }

        func advance(by delta: Float = 0) {
            let offscreen = host.offscreen
            host.placeAtPackagePlaces()
            guard
                var runtime = host.runtime,
                let world = host.world,
                let residents = world.packageResidents(),
                let clock = world.packageClock
            else { return }
            var bases = ActorPackageRuntime.residentBases(residents)
            if world.packageDrivesPlayer {
                bases[.player] = PackageCoordinator.playerBase
            }
            let restarted = endRestarts(residents: bases, runtime: &runtime, clock: clock)
            let change = PackageCore.reconcile(registered: host.registeredActors, residents: bases)
            let ended = departUnlessRebuilt(
                change.departed, world: world, runtime: &runtime, clock: clock
            )
            for arrival in change.arrived {
                register(arrival, after: restarted, world: world, runtime: &runtime)
            }

            host.sharesFrameContext = true
            defer {
                host.sharesFrameContext = false
                host.frameContext = nil
                host.frameCandidates = nil
            }
            let live = { host.conditionContext(clock: clock) }
            host.aliasRefreshSeconds -= delta
            if host.aliasRefreshSeconds <= 0 || !change.arrived.isEmpty {
                host.aliasRefreshSeconds = PackageCoordinator.aliasRefreshInterval
                offscreen.aliasStacks = world.packageAliasStacks()
                runtime.setAliasStacks(
                    offscreen.aliasStacks, actors: host.registeredActors.keys.sorted(), clock: clock
                ) { host.conditionContext(clock: clock) }
            }
            host.applySituations(to: &runtime, clock: clock, delta: delta, context: live)
            host.noteFallen(in: &runtime)
            runtime.advance(clock: clock, frameSeconds: delta) { _ in live() }
            if host.restHasEnded {
                runtime.pickAgain(clock: clock, context: live)
            }
            host.runtime = runtime
            for (actor, package) in restarted.ended + ended {
                world.reportProcedure(.end, actor: actor, package: package)
            }
            let arrivals = arrivals(
                change.arrived.map(\.actor), hasNewSession: host.instantEntries.awaitsSession
            )
            host.restHasEnded = false
            host.instantEntries.note(change.arrived.map(\.actor), world: world)
            host.placeArrivals(change.arrived.map(\.actor), clock: clock)
            advanceOffscreen(by: delta, clock: clock, residents: Set(bases.keys))
            host.advanceFlights(by: delta)
            host.advanceTrees(by: delta)
            Placement(owner: host).place(arrivals)
            host.applyStances()
            host.noteServices()
        }

        private func register(
            _ arrival: PackageArrival, after restarted: PackageRestarts, world: any PackageWorld,
            runtime: inout ActorPackageRuntime
        ) {
            let (actor, base) = (arrival.actor, arrival.base)
            if !host.instantEntries.awaitsSession {
                (world as? any OffscreenScheduleWorld)?.standArrived(actor)
            }
            let roll = world.packageLeveledRoll(of: actor, base: base)
            guard
                attempt({ try runtime.register(actor: actor, base: base, roll: roll) }) != nil
            else { return }
            host.registeredActors[actor] = base
            runtime.setRidden(host.picksNothing(actor), actor: actor)
            runtime.takeScenePackage(
                of: actor, from: restarted.scenes[actor] ?? host.offscreen.runtime
            )
            host.offscreen.unregister(actor)
        }

        /// An actor whose cell build still runs stays registered and keeps its package.
        private func departUnlessRebuilt(
            _ departed: [ReferenceKey], world: any PackageWorld,
            runtime: inout ActorPackageRuntime, clock: GameClock
        ) -> [(actor: ReferenceKey, package: Package)] {
            host.awaitingRebuild = host.instantEntries.awaitsSession ? []
                : Set(departed.filter(world.packageActorAwaitsRebuild))
            return depart(
                departed.filter { !host.awaitingRebuild.contains($0) },
                runtime: &runtime, clock: clock
            )
        }

        /// Actors of an unloaded cell, and disabled ones, leave the package runtime. Returns
        /// the service packages that end with them.
        func depart(
            _ departed: [ReferenceKey], runtime: inout ActorPackageRuntime, clock: GameClock
        ) -> [(actor: ReferenceKey, package: Package)] {
            var ended: [(actor: ReferenceKey, package: Package)] = []
            var goesOn: [OffscreenDeparture] = []
            for actor in departed {
                let point = (host.world as? any OffscreenScheduleWorld)?.haltDeparted(actor)
                if let package = host.takeEndedService(of: actor) {
                    ended.append((actor, package))
                }
                let left = runtime
                runtime.unregister(actor: actor)
                host.registeredActors.removeValue(forKey: actor)
                let start = host.packageStarts.removeValue(forKey: actor)
                if let execution = host.executions.removeValue(forKey: actor) {
                    goesOn.append(OffscreenDeparture(
                        actor: actor, execution: execution, start: start, point: point,
                        runtime: left
                    ))
                }
                host.heldSteps.removeValue(forKey: actor)
                host.seatTurns.removeValue(forKey: actor)
                host.keepRide(of: actor, runtime: &runtime)
                if host.isRidden(actor) {
                    host.lostMounts.insert(actor)
                }
                host.endTransientSteps(of: actor)
            }
            if let world = host.world as? any OffscreenScheduleWorld {
                host.offscreen.take(goesOn, world: world, clock: clock)
            }
            return ended
        }
    }
}
