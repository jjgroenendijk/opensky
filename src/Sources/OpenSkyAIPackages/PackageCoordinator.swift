// The shell of the package domain: keeps the package selector's actors in step
// with the resident ACHRs and advances it on the game clock. The selection
// rules live in `ActorPackageRuntime`. See docs/engine/coordinators.md.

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
    /// How the actor moves now: sprint and sneak make a follower match it.
    func packageActorGait(_ actor: ReferenceKey) -> LocomotionGait?
    /// The world point a package location names, or nil when OpenSky cannot place it.
    func packagePlace(
        of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
    ) -> PackagePlace?
    func movePackageActor(_ move: PackageMove) -> PackageMoveResult
    /// The packages each filled quest alias adds to its actor.
    func packageAliasStacks() -> [ReferenceKey: PackageAliasStack]
    /// The points a patrol walks, from its start marker along the linked references.
    func packagePatrolPath(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SIMD3<Float>]?
    /// A free seat of the furniture, one of `animation` first, or nil when it has none
    /// or is not loaded.
    func packageSeat(
        in furniture: ReferenceKey, actor: ReferenceKey, animation: UInt16
    ) -> PackageSeat?
    /// A free seat in a sandbox's area that the actor may use, reserved for it.
    func packageSandboxSeat(for actor: ReferenceKey, in request: SandboxSeatRequest) -> PackageSeat?
    /// The actor sits down in `seat`.
    func seatPackageActor(_ actor: ReferenceKey, in seat: PackageSeat)
    /// Turns a standing actor to `heading` and returns the turn still left, in radians.
    /// Nil when the actor cannot turn.
    func turnPackageActor(
        _ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float
    ) -> Float?
    /// The actor leaves `seat`, or nil when it never sat, and frees every seat it reserved.
    func unseatPackageActor(_ actor: ReferenceKey, from seat: PackageSeat?)
    /// The seat the actor sits in now; nil while it stands or gets up.
    func packageActorSeat(_ actor: ReferenceKey) -> PackageSeat?
    /// A held package started, finished, or was left. Its fragments run here.
    func packageProcedure(_ event: PackageScriptEvent)
    /// Seats `rider` on its horse and returns the horse, or nil when it has none loaded.
    func mountPackageActor(_ rider: ReferenceKey) -> ReferenceKey?
    func dismountPackageActor(_ rider: ReferenceKey)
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
    /// The code-driven behaviour each actor is in, which picks an override package list.
    /// One call for all, so the world scans its actors once.
    func packageSituations(of actors: [ReferenceKey]) -> [ReferenceKey: PackageSituation]
    /// False when every mover slot is taken and `actor` has none, so a move would wait.
    func packageMoverHasRoom(for actor: ReferenceKey) -> Bool
    /// True while the idle runtime holds an idle marker for the actor.
    func packageActorHoldsIdleMarker(_ actor: ReferenceKey) -> Bool
    /// True for an actor that flies where its package sends it, such as a dragon.
    func packageActorFlies(_ actor: ReferenceKey) -> Bool
    /// A sandbox activity's time ran out, so the actor lets go of its idle marker.
    func packageSandboxActivityEnded(_ activity: SandboxActivity, actor: ReferenceKey)
}

extension PackageWorld {
    public func packageActorGait(_: ReferenceKey) -> LocomotionGait? {
        nil
    }

    public func packageAliasStacks() -> [ReferenceKey: PackageAliasStack] {
        [:]
    }

    public func packagePatrolPath(
        from _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> [SIMD3<Float>]? {
        nil
    }

    public func packageSeat(
        in _: ReferenceKey, actor _: ReferenceKey, animation _: UInt16
    ) -> PackageSeat? {
        nil
    }

    public func packageSandboxSeat(
        for _: ReferenceKey, in _: SandboxSeatRequest
    ) -> PackageSeat? {
        nil
    }

    public func seatPackageActor(_: ReferenceKey, in _: PackageSeat) {}

    public func unseatPackageActor(_: ReferenceKey, from _: PackageSeat?) {}

    public func packageProcedure(_: PackageScriptEvent) {}

    public func mountPackageActor(_: ReferenceKey) -> ReferenceKey? {
        nil
    }

    public func dismountPackageActor(_: ReferenceKey) {}

    public var packageDrivesPlayer: Bool {
        false
    }

    public func packageLeveledRoll(of _: ReferenceKey, base _: FormID) -> LeveledRoll? {
        nil
    }

    public func packageReference(
        _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> ReferenceKey? {
        nil
    }

    public func packageAction(_: PackageAction, actor _: ReferenceKey) -> PackageActionResult {
        .failed
    }

    public func stopPackageActor(_: ReferenceKey) {}

    public func packageActorActivity(_: ReferenceKey) -> PackageActorActivity {
        .free
    }

    public func packageSituations(
        of actors: [ReferenceKey]
    ) -> [ReferenceKey: PackageSituation] {
        actors.reduce(into: [:]) { result, actor in
            if packageActorActivity(actor) == .fighting {
                result[actor] = .combat
            }
        }
    }

    public func packageMoverHasRoom(for _: ReferenceKey) -> Bool {
        true
    }

    public func packageActorHoldsIdleMarker(_: ReferenceKey) -> Bool {
        false
    }

    public func packageActorFlies(_: ReferenceKey) -> Bool {
        false
    }

    public func packageSandboxActivityEnded(_: SandboxActivity, actor _: ReferenceKey) {}
}

/// The begin, end, or change of one actor's package, which runs the package's fragment.
/// A change is the actor leaving the package, whether it completed or not.
nonisolated public struct PackageScriptEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case begin
        case end
        case change
    }

    let kind: Kind
    public let actor: ReferenceKey
    public let package: Package

    /// The package's flags ask the actor to unlock its doors now: at the start, or as the
    /// package changes (docs/engine/crime.md#opened-by-the-owner).
    public var unlocksDoors: Bool {
        switch kind {
        case .begin: package.general.flags.contains(.unlockDoorsAtStart)
        case .change: package.general.flags.contains(.unlockDoorsOnChange)
        case .end: false
        }
    }

    /// The idle and the line the package's record gives this event.
    public var action: Package.EventAction? {
        switch kind {
        case .begin: package.action(on: .begin)
        case .end: package.action(on: .end)
        case .change: package.action(on: .change)
        }
    }

    /// What the event does to the actor's weapon: true draws it, false puts it away.
    /// A package that begins follows its own flags. One that ends or changes puts
    /// away the weapon it held drawn; the next package draws again if it wants to.
    public var weaponChange: Bool? {
        switch kind {
        case .begin:
            if package.holdsWeaponDrawn {
                return true
            }
            return package.keepsWeaponsAway ? false : nil
        case .end, .change:
            return package.holdsWeaponDrawn ? false : nil
        }
    }

    /// The PACK fragment flag: 0x01 begin, 0x02 end, 0x04 change (docs/formats/vmad.md).
    public var fragmentSlot: UInt32 {
        switch kind {
        case .begin: 0x01
        case .end: 0x02
        case .change: 0x04
        }
    }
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
    public private(set) var mounts: [ReferenceKey: ReferenceKey] = [:]
    let movement: PackageMovement
    let settings: PackageSettings
    public internal(set) var bumps = BumpReactions()
    /// The newest move result per actor, for `state packages`.
    public private(set) var lastMoves: [ReferenceKey: NPCMoveCommandResult] = [:]
    /// Actors a follower command drives; none of their packages runs meanwhile.
    public internal(set) var commandedActors: Set<ReferenceKey> = []
    /// The schedules of the persistent actors no loaded cell holds.
    public let offscreen: OffscreenSchedule
    /// Set by a new game and by a rest; the next update then places every persistent actor.
    public internal(set) var placementDue = false

    public func offscreenReadout(for actor: ReferenceKey) -> String? {
        offscreen.readout(for: actor)
    }

    public var processReadout: [String: Double] {
        FrameSteps(host: self).processReadout
    }

    weak let world: (any PackageWorld)?
    let store: PackageStore?
    /// Real seconds until the alias stacks are read again.
    private var aliasRefreshSeconds: Float = 0
    /// Actors that keep watching a fight that just ended.
    var spectators = SpectatorMemory()
    private static let aliasRefreshInterval: Float = 1
    /// A walking actor leaves residency for a few frames while it moves into the next
    /// cell. A shorter absence keeps its package and procedure.
    private static let departureGraceSeconds: Float = 1
    /// The `Player` `NPC_` record in `Skyrim.esm`.
    static let playerBase = FormID(0x7)
    private var absentSeconds: [ReferenceKey: Float] = [:]
    /// One condition context for every actor in one `advance(by:)`. A context walks every
    /// loaded reference, and a cell of new actors built one per actor in a frame.
    private var frameContext: ConditionContext?
    private var sharesFrameContext = false
    /// How deep each actor is in procedure steps now. An act the world finishes at once
    /// feeds its result back in the same call, so a repeating tree would never return.
    var stepDepth: [ReferenceKey: Int] = [:]
    /// Results that came back too deep; each reaches its procedure on the next tick.
    var heldSteps: [ReferenceKey: [(event: PackageProcedureEvent, leaf: Int)]] = [:]
    /// Actors at their seat that still turn to its heading.
    var seatTurns: [ReferenceKey: FurnitureSeatTurn] = [:]
    /// Seats whose package ended while the actor sat in them. The next package keeps the
    /// seat when it uses it; else the actor gets up (docs/engine/furniture.md).
    var keptSeats: [ReferenceKey: PackageSeat] = [:]
    /// Seconds since a walk of the actor gave up. Its failed package starts again after
    /// `failedWalkRetrySeconds`. OpenSky's value (docs/engine/unverified-values.md).
    var failedWalkSeconds: [ReferenceKey: Float] = [:]
    static let failedWalkRetrySeconds: Float = 10
    /// The game runs up to 20 steps of a tree in one update
    /// (docs/engine/package-schedules.md#travel-arrival).
    static let maxStepDepth = 20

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

    /// A new game and a rest put every persistent actor at the place of its package for
    /// the hour (docs/engine/unloaded-actors.md). It waits for the next update, when the
    /// new hour is set.
    public func placeActorsAtPackagePlaces() {
        placementDue = true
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

    /// Whether `actor` is held out of scheduled selection.
    public func isSuspended(_ actor: ReferenceKey) -> Bool {
        runtime?.isSuspended(actor) ?? false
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
        syncExecution(actor)
    }

    /// Picks `actor`'s package again now, as `EvaluatePackage` asks.
    public func evaluate(_ actor: ReferenceKey) {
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
        syncExecution(actor)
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

    // MARK: - Scene and alias packages

    /// Runs the packages ahead of the actor's schedule, or keeps them running.
    public func runOverride(
        _ override: PackageOverride, actor: ReferenceKey
    ) -> PackageOverrideProgress {
        guard
            var runtime, let world, let clock = world.packageClock,
            registeredActors[actor] != nil else { return .notSimulated }
        // A scene asks every frame; only a new override needs the costly context.
        if runtime.override(for: actor) != override {
            guard
                runtime.setOverride(
                    override, actor: actor, clock: clock,
                    context: world.packageConditionContext(clock: clock)
                ) else { return .notSimulated }
            self.runtime = runtime
        }
        syncExecution(actor)
        return executions[actor]?.isDone == true ? .done : .running
    }

    /// Hands the actor back to its schedule, when `owner` still holds it.
    public func clearOverride(owner: PackageOverrideOwner, actor: ReferenceKey) {
        guard
            var runtime, let world, let clock = world.packageClock,
            runtime.override(for: actor)?.owner == owner
        else { return }
        runtime.clearOverride(
            owner: owner, actor: actor, clock: clock,
            context: world.packageConditionContext(clock: clock)
        )
        self.runtime = runtime
        leaveExecution(of: actor)
        updateMount(actor, rides: false)
    }

    /// A move the procedure asked for ended.
    public func movementSettled(actor: ReferenceKey, reason: NPCMovementSettleReason) {
        let event: PackageProcedureEvent
        switch reason {
        case .arrival: event = .arrived
        case .giveUp: event = reachedFurniture(actor) ? .arrived : .movementFailed
        default: return
        }
        let rider = mounts.first { $0.value == actor }?.key ?? actor
        guard !commandedActors.contains(rider), let mover = executions[rider]?.runner.mover
        else { return }
        if event == .movementFailed {
            failedWalkSeconds[rider] = 0
        }
        let atMarker = event == .arrived && arrivesAtIdleMarker(rider, leaf: mover)
        step(rider, with: atMarker ? .arrivedAtIdleMarker : event, leaf: mover)
    }

    /// Runs the end fragment once for each time the package ended since `before`.
    func reportEnds(of actor: ReferenceKey, since before: Int) {
        guard
            let execution = executions[actor], execution.ends > before,
            let package = attempt({ try store?.resolve(execution.package).package })
        else { return }
        world?.reportProcedure(.end, actor: actor, package: package)
    }

    func updateMount(_ actor: ReferenceKey, rides: Bool) {
        guard let world else { return }
        if rides, mounts[actor] == nil, let horse = world.mountPackageActor(actor) {
            mounts[actor] = horse
        } else if !rides, mounts.removeValue(forKey: actor) != nil {
            world.dismountPackageActor(actor)
        }
    }

    public func readouts() -> [PackageActorReadout] {
        runtime?.readouts() ?? []
    }

    public func readout(for actor: ReferenceKey) -> PackageActorReadout? {
        readouts().first { $0.actor == actor }
    }
}

extension PackageCoordinator {
    /// The `PKCU` template of `package`, or nil for a package built without one.
    public func template(of package: FormID) -> FormID? {
        store?.package(package)?.template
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
            let turn = offscreen.turn
            let timescale = (world as? any OffscreenScheduleWorld)?.offscreenTimescale
                ?? GameClock.defaultTimescale
            return [
                "high": Double(host.registeredActors.count),
                "middleHigh": 0,
                "middleLow": Double(offscreen.count(of: .middleLow)),
                "low": Double(offscreen.count(of: .low)),
                "lowUpdateGameSeconds": OffscreenScheduleCore.updateSeconds(timescale: timescale),
                "lowPassPlace": Double(turn.place),
                "lowPassLength": Double(turn.waiting.count),
                "overBudgetCount": Double(turn.overBudgetCount),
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
            let change = PackageCore.reconcile(registered: host.registeredActors, residents: bases)
            host.absentSeconds = host.absentSeconds.filter { bases[$0.key] == nil }
            depart(change.departed, delta: delta, runtime: &runtime)
            for arrival in change.arrived {
                let roll = world.packageLeveledRoll(of: arrival.actor, base: arrival.base)
                guard
                    attempt({
                        try runtime.register(actor: arrival.actor, base: arrival.base, roll: roll)
                    })
                    != nil
                else { continue }
                host.registeredActors[arrival.actor] = arrival.base
            }

            host.sharesFrameContext = true
            defer {
                host.sharesFrameContext = false
                host.frameContext = nil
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
            runtime.advance(clock: clock, frameSeconds: delta) { _ in live() }
            host.runtime = runtime
            host.placeArrivals(change.arrived.map(\.actor), clock: clock)
            if let offscreenWorld = world as? any OffscreenScheduleWorld {
                offscreen.advance(
                    world: offscreenWorld, clock: clock, frameSeconds: delta,
                    residents: Set(bases.keys), context: live
                )
            }
            host.advanceTrees(by: delta)
        }

        /// An actor away for the departure grace leaves the package runtime.
        private func depart(
            _ departed: [ReferenceKey], delta: Float, runtime: inout ActorPackageRuntime
        ) {
            for actor in departed {
                let away = (host.absentSeconds[actor] ?? 0) + delta
                host.absentSeconds[actor] = away
                guard away >= PackageCoordinator.departureGraceSeconds else { continue }
                host.absentSeconds[actor] = nil
                runtime.unregister(actor: actor)
                host.registeredActors.removeValue(forKey: actor)
                host.executions.removeValue(forKey: actor)
                host.heldSteps.removeValue(forKey: actor)
                host.seatTurns.removeValue(forKey: actor)
                host.mounts.removeValue(forKey: actor)
                host.movement.drop(actor)
            }
        }
    }
}
