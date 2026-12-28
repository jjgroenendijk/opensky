// The procedure tree of each actor no loaded cell holds, and its handover to and from the
// loaded actors.

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
import OpenSkyWorldState

/// The current package of an unloaded actor, and how far it is.
nonisolated struct OffscreenRun: Equatable, Sendable {
    var execution: PackageOverrideExecution
    var actor: OffscreenActor
    /// Where the actor stood when the package began.
    var start: OffscreenPlace
    var walk: OffscreenWalk?
    /// The game second of the last update; nil before the first one.
    var updatedAt: Double?
    /// The gait of the actor's last loaded moment, which it keeps.
    var runs = false
}

/// The package an actor ran when it left the loaded cells.
nonisolated struct OffscreenDeparture {
    let actor: ReferenceKey
    let execution: PackageOverrideExecution
    let start: PackageStart?
    /// How far the actor walked; nil when it stood still.
    var point: SIMD3<Float>?
    /// The loaded actors' packages as the actor left them, for a scene package it holds.
    var runtime: ActorPackageRuntime?
}

extension OffscreenSchedule {
    private static let secondsPerDay: Double = 86400
    /// An actor that was loaded at the save and is not after the load was last updated half a
    /// game hour ago (docs/skyrim/actors/unloaded-actors.md#new-game-enabling-and-saves).
    static let secondsBeforeLoad: Double = 1800

    /// One update of an actor: its package's steps, and its walk.
    func runProcedures(
        of actor: OffscreenActor, world: any OffscreenScheduleWorld, clock: GameClock,
        context: ConditionContext, skip: PackageTimeSkip? = nil
    ) {
        guard !ridden.values.contains(actor.key) else { return }
        let now = clock.totalGameSeconds
        var actor = actor
        actor.aliasQuest = runtime?.holdingQuest(for: actor.key)
        guard let package = runtime?.currentPackage(for: actor.key) else {
            dropRun(of: actor.key, world: world)
            steps[actor.key] = OffscreenStep(
                kind: .stays, package: nil, place: actor.place, gameSeconds: now
            )
            return
        }
        let before = runs[actor.key]
        // Read before `begin`, which takes the saved run.
        let wasLoaded = before == nil && waitingRuns[actor.key].map { $0.unloaded == nil } == true
        var session = session(of: actor, package: package, world: world, (clock, context))
        var run = begin(package, session: &session, world: world)
        let endedBefore = run.execution.isDone
        var stepper = OffscreenStepper(
            world: world, session: session,
            elapsed: Self.realSeconds(
                from: run.updatedAt ?? before?.updatedAt
                    ?? (wasLoaded ? now - Self.secondsBeforeLoad : nil),
                to: now,
                timescale: world.offscreenTimescale
            ),
            speed: world.offscreenSpeed(of: actor, runs: run.runs), walk: run.walk,
            skip: skip
        )
        stepper.flightSpeed = world.offscreenFlightSpeed(of: actor, runs: run.runs)
        stepper.run(&run.execution.runner)
        // The save does not hold the path of a loaded actor, so its walk gets it at once.
        if wasLoaded, let walk = stepper.walk, walk.path == .wanted {
            stepper.walk?.path = world.offscreenPath(of: stepper.session.actor, to: walk.goal)
                .map { .points($0) } ?? .noRoute
            _ = stepper.go(to: walk.goal, within: walk.radius)
        }
        run.walk = stepper.walk
        run.actor = stepper.session.actor
        run.updatedAt = now
        runs[actor.key] = run
        if run.actor.place != actor.place {
            move(actor.key, to: run.actor.place, world: world)
        }
        if run.walk?.path == .wanted {
            wantPath(for: actor.key)
        }
        if run.execution.isDone, !endedBefore {
            world.reportProcedure(.end, actor: actor.key, package: package.package)
        }
        noteEnd(of: run, clock: clock, context: context)
        steps[actor.key] = OffscreenStep(
            kind: stepper.stepKind,
            package: package.package.formID, place: run.actor.place, gameSeconds: now
        )
    }

    /// The real seconds between two game times. A clock that went back passed midnight.
    static func realSeconds(from last: Double?, to now: Double, timescale: Float) -> Float {
        guard let last, timescale > 0 else { return 0 }
        let passed = now >= last ? now - last : now - last + secondsPerDay
        return Float(max(0, passed)) / timescale
    }

    /// The actor's run of `package`: the present one, or a new one from its first step.
    private func begin(
        _ package: ResolvedPackage, session: inout OffscreenTreeSession,
        world: any OffscreenScheduleWorld
    ) -> OffscreenRun {
        let actor = session.actor
        if let run = resumed(package, session: &session, world: world) {
            return run
        }
        if var run = runs[actor.key], run.execution.package == package.package.formID {
            _ = run.execution.runner.goOn(host: &session)
            return run
        }
        let runsNow = runs[actor.key]?.runs ?? false
        dropRun(of: actor.key, world: world)
        var run = OffscreenRun(
            execution: PackageOverrideExecution(
                package: package, fromSchedule: runtime?.hold(for: actor.key) == nil
            ),
            actor: actor, start: actor.place
        )
        run.runs = runsNow
        _ = run.execution.runner.start(host: &session)
        noteCompleting(package, actor: actor.key)
        world.reportProcedure(.begin, actor: actor.key, package: package.package)
        return run
    }

    func noteCompleting(_ package: ResolvedPackage, actor: ReferenceKey) {
        if runtime?.override(for: actor) == nil, runtime?.mustComplete(package) == true {
            runtime?.setCompleting(package.package.formID, actor: actor)
        }
    }

    /// The steps `package` would start with, for an actor that has not begun it.
    func opening(
        of package: ResolvedPackage, actor: OffscreenActor,
        world: any OffscreenScheduleWorld, _ moment: (clock: GameClock, context: ConditionContext)
    ) -> PackageOverrideExecution {
        var session = session(of: actor, package: package, world: world, moment)
        var execution = PackageOverrideExecution(package: package)
        _ = execution.runner.start(host: &session)
        return execution
    }

    func dropRun(of actor: ReferenceKey, world: any OffscreenScheduleWorld) {
        guard let run = runs.removeValue(forKey: actor) else { return }
        if runtime?.completing(for: actor) == run.execution.package {
            runtime?.setCompleting(nil, actor: actor)
        }
        if let package = attempt({ try store?.resolve(run.execution.package).package }) {
            world.reportProcedure(.change, actor: actor, package: package)
        }
    }

    /// A finished package lets the schedule pick again, for its "Must Complete" and "Once Per
    /// Day" flags.
    private func noteEnd(of run: OffscreenRun, clock: GameClock, context: ConditionContext) {
        guard
            run.execution.runner.isOver,
            runtime?.releasesWhenEnded(run.actor.key) == true
        else { return }
        runtime?.packageEnded(actor: run.actor.key, clock: clock, context: context)
    }

    private func session(
        of actor: OffscreenActor, package: ResolvedPackage, world: any OffscreenScheduleWorld,
        _ moment: (clock: GameClock, context: ConditionContext)
    ) -> OffscreenTreeSession {
        let run = runs[actor.key].flatMap {
            $0.execution.package == package.package.formID ? $0 : nil
        }
        var context = moment.context
        if let functions = runtime?.conditionFunctions {
            context.functions = functions
        }
        return OffscreenTreeSession(
            world: world, actor: actor, start: run?.start ?? actor.place,
            values: run?.execution.values ?? PackageOverrideExecution.values(of: package),
            seed: UInt64(package.package.formID.rawValue),
            translation: store?.translation(of: package.definition.formID), clock: moment.clock,
            context: context
        )
    }

    // MARK: - Changes of level

    /// Takes over the packages of persistent actors whose cells unloaded.
    func take(
        _ departed: [OffscreenDeparture], world: any OffscreenScheduleWorld, clock: GameClock
    ) {
        guard !departed.isEmpty else { return }
        let actors = Dictionary(world.offscreenActors().map { ($0.key, $0) }) { first, _ in first }
        for departure in departed {
            if let actor = actors[departure.actor] {
                take(departure, of: actor, world: world, clock: clock)
            }
        }
    }

    /// The actor gives up its seat, and its steps go on in their cheap versions.
    private func take(
        _ departure: OffscreenDeparture, of offscreen: OffscreenActor,
        world: any OffscreenScheduleWorld, clock: GameClock
    ) {
        let execution = departure.execution
        guard
            let functions = runtime?.conditionFunctions,
            let package = attempt({ try store?.resolve(execution.package) })
        else { return }
        var actor = offscreen
        // The write of a script or a door that sent the actor elsewhere stays.
        if
            let point = departure.point, let start = departure.start,
            SceneSpace.match(start.space, actor.place.space)
        {
            actor.place = actor.place.moved(to: point)
            move(actor.key, to: actor.place, world: world)
        }
        if departure.runtime?.override(for: actor.key) != nil, register(actor) {
            runtime?.takeScenePackage(of: actor.key, from: departure.runtime)
        }
        actor.aliasQuest = runtime?.holdingQuest(for: actor.key)
            ?? aliasStacks[actor.key]?.first?.quest
        let start = departure.start.flatMap { $0.place(near: actor.place) } ?? actor.place
        var context = ConditionContext()
        context.functions = functions
        var session = OffscreenTreeSession(
            world: world, actor: actor, start: start, values: execution.values,
            seed: UInt64(package.package.formID.rawValue),
            translation: store?.translation(of: package.definition.formID), clock: clock,
            context: context
        )
        var run = OffscreenRun(execution: execution, actor: actor, start: start)
        run.execution.seat = nil
        run.runs = execution.gait == .run
        run.updatedAt = clock.totalGameSeconds
        _ = run.execution.runner.changeLevel(host: &session)
        runs[actor.key] = run
    }

    /// Gives the package of an actor whose cell loaded to the full versions, when it is still
    /// `package`.
    func release(_ actor: ReferenceKey, package: FormID) -> PackageOverrideExecution? {
        guard let run = runs.removeValue(forKey: actor), run.execution.package == package else {
            return nil
        }
        return run.execution
    }
}

extension PackageStart {
    /// The start as a place, when it lies in the space of `place`.
    fileprivate func place(near place: OffscreenPlace) -> OffscreenPlace? {
        guard SceneSpace.match(space, place.space) else { return nil }
        return place.moved(to: position)
    }
}

extension OffscreenStepper {
    /// Runs each procedure once, and what follows a Find at once, up to 20 steps of the tree.
    mutating func run(_ runner: inout PackageTreeRunner) {
        var updated: Set<Int> = []
        for _ in 0 ..< PackageCoordinator.maxStepDepth {
            guard
                let node = runner.runningNodes.first(where: {
                    !updated.contains($0) && runner.running[$0].map(Self.isUpdated) == true
                }),
                var leaf = runner.running[node]
            else { break }
            updated.insert(node)
            objectLists = runner.objectLists
            let end = step(&leaf.machine, leaf: leaf.leaf)
            switch end {
            case nil: break
            case .success?: leaf.machine.state = .complete
            case .failure?: leaf.machine.state = .failed
            }
            runner.running[node] = leaf
            runner.settle(node, host: &session)
            runner.balance(host: &session)
        }
        guard !keepsWalk, let walk else { return }
        // The walk of a greeting outlives its step.
        if runner.runningMachines.allSatisfy(\.isFinished) {
            go(to: walk.goal, within: walk.radius)
        } else {
            self.walk = nil
        }
    }

    /// The last step stays after its success, and these kinds are tested again.
    private static func isUpdated(_ leaf: PackageRunningLeaf) -> Bool {
        leaf.machine.state != .complete || [.travel, .flee, .find].contains(leaf.leaf.kind)
    }
}
