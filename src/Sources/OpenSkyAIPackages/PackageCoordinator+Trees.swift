// Runs the procedure tree of each simulated actor's current package: one a scene or a
// quest alias holds, or one the actor's own schedule picked.
// See docs/skyrim/ai/package-schedules.md, "Procedure tree" and "In a session".

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// A walk that found every mover slot taken, and its place in the queue.
nonisolated struct PackagePendingMove: Equatable, Sendable {
    /// The walk's points; the last is its goal.
    let points: [SIMD3<Float>]
    let ticket: Int
}

extension PackageCoordinator {
    /// Starts, keeps, or drops each actor's tree, gives waiting walks a free slot, then
    /// ticks every running tree. The actors of a replaced world run none, because they would
    /// act on the state of the new one.
    func advanceTrees(by delta: Float) {
        guard !instantEntries.awaitsSession else { return }
        movement.beginFrame()
        settleRides(by: delta)
        let waiting = Set(executions.filter(\.value.runner.goesOn).keys)
        let placed = takePlacedSandboxes()
        for actor in Set(executions.keys).union(registeredActors.keys).sorted() {
            syncExecution(actor)
        }
        pickAgain(placed)
        enterFurnitureInstantly()
        retryWaitingMoves()
        for actor in executions.keys.sorted() where !isFallen(actor) {
            if waiting.contains(actor) {
                goOn(actor)
            }
            tick(actor, by: delta)
        }
        for (actor, execution) in executions {
            runtime?.setFinished(execution.runner.hasEnded, actor: actor)
        }
    }

    /// Starts the steps of the actor's tree that waited for this update, and its failed ones.
    private func goOn(_ actor: ReferenceKey) {
        guard let before = executions[actor]?.isDone, var session = session(for: actor) else {
            return
        }
        let commands = changeTree(of: actor) { $0.goOn(host: &session) }
        apply(commands, actor: actor, endedBefore: before)
    }

    /// Changes a copy of the actor's tree and puts it back. A step's condition may read
    /// `executions`, and Swift stops the program when a change in place still holds it.
    func changeTree(
        of actor: ReferenceKey, _ change: (inout PackageTreeRunner) -> [PackageTreeCommand]
    ) -> [PackageTreeCommand] {
        guard var runner = executions[actor]?.runner else { return [] }
        let commands = change(&runner)
        executions[actor]?.runner = runner
        return commands
    }

    /// Starts the tree of the actor's current package when the package changed, and
    /// drops the tree when the actor may not run one now.
    func syncExecution(_ actor: ReferenceKey) {
        guard !isFallen(actor) else { return }
        notePackageStart(of: actor)
        guard
            let runtime, let world, let current = runtime.currentPackage(for: actor),
            runsTree(actor, package: current)
        else {
            leaveExecution(of: actor)
            settleKeptSeat(of: actor, next: nil)
            return
        }
        guard executions[actor]?.package != current.package.formID else {
            releaseIfEnded(actor)
            return
        }
        guard world.packageActorPosition(actor) != nil, var session = session(for: actor) else {
            return
        }
        leaveExecution(of: actor)
        let fromSchedule = runtime.hold(for: actor) == nil
        let paused = resumedSteps(of: actor, package: current.package.formID)
        let left = offscreen.release(actor, package: current.package.formID) ?? paused
        let fresh = PackageOverrideExecution(
            package: current, fromSchedule: fromSchedule, speeds: settings.speeds
        )
        let kept = resumedExecution(of: actor, as: fresh, host: &session) ?? left
        var execution = kept ?? fresh
        let commands = kept == nil
            ? execution.runner.start(host: &session)
            : execution.runner.changeLevel(host: &session)
        updateMount(actor, for: execution)
        executions[actor] = execution
        heldPositions[actor] = nil
        settleKeptSeat(of: actor, next: execution)
        // An own or quest alias package with "Must Complete" stays until its tree ends; a
        // scene package does not (docs/skyrim/ai/package-schedules.md#when-to-pick-again).
        if runtime.override(for: actor) == nil, runtime.mustComplete(current) {
            self.runtime?.setCompleting(current.package.formID, actor: actor)
        }
        if kept == nil {
            world.reportProcedure(.begin, actor: actor, package: current.package)
        }
        apply(commands, actor: actor, endedBefore: kept?.isDone ?? false)
    }

    /// A ridden mount runs none. A scene or alias package runs unless a follower command holds
    /// the actor or the actor fights. The actor's own package also waits while a conversation
    /// or arrest holds the actor. A dead actor has no package at all
    /// (docs/skyrim/scripting/condition-functions-states.md).
    private func runsTree(_ actor: ReferenceKey, package: ResolvedPackage) -> Bool {
        guard let runtime, let world, !commandedActors.contains(actor), !isRidden(actor)
        else { return false }
        let activity = world.packageActorActivity(actor)
        guard activity != .dead else { return false }
        if runtime.hold(for: actor) != nil {
            return actor == .player || activity != .fighting
                || runtime.fights(actor, running: package)
        }
        guard actor != .player, !runtime.isSuspended(actor) else { return false }
        switch activity {
        case .free: return true
        case .fighting:
            return runtime.fights(actor, running: package)
        case .dead, .aiDisabled: return false
        }
    }

    /// An own package, or a "Must Complete" alias package, whose tree ended lets the
    /// schedule pick again, for its "Must Complete" and "Once Per Day" flags.
    private func releaseIfEnded(_ actor: ReferenceKey) {
        guard
            var runtime, let world, let clock = world.packageClock,
            let execution = executions[actor],
            execution.fromSchedule || runtime.completing(for: actor) == execution.package,
            execution.runner.isOver, runtime.releasesWhenEnded(actor)
        else { return }
        runtime.packageEnded(
            actor: actor, clock: clock, context: conditionContext(clock: clock)
        )
        self.runtime = runtime
    }

    /// Drops the actor's tree and runs the change fragment of the package it left. A
    /// schedule walk stops with it, unless a fight now moves the actor.
    func leaveExecution(of actor: ReferenceKey) {
        movement.forget(actor)
        seatTurns[actor] = nil
        guard let execution = executions.removeValue(forKey: actor) else { return }
        keepHeldPosition(of: actor, from: execution)
        let eats = execution.runner.running.values.contains { $0.machine.state == .eating }
        if eats || execution.sandboxMachine?.state == .sandboxing(.eatStanding) {
            world?.packageSandboxActivityEnded(.eatStanding, actor: actor)
        }
        if let intruder = execution.warnedIntruder {
            _ = world?.packageAction(.endWarning(intruder, sheathes: false), actor: actor)
        }
        endPursuit(of: actor)
        if let use = weaponUses.removeValue(forKey: actor) {
            _ = world?.packageAction(.endWeaponUse(use), actor: actor)
        }
        if runtime?.completing(for: actor) == execution.package {
            runtime?.setCompleting(nil, actor: actor)
        }
        if
            execution.fromSchedule, execution.runner.mover != nil,
            world?.packageActorActivity(actor) == .free
        {
            world?.stopPackageActor(mounts[actor] ?? actor)
        }
        // A seat reserved on the walk there is freed too, though the actor never sat.
        // A seat the actor sits in waits for the next package.
        if let seat = execution.seat, world?.packageActorSeat(actor) == seat {
            keptSeats[actor] = seat
            world?.unseatPackageActor(actor, from: nil)
        } else {
            world?.unseatPackageActor(actor, from: execution.seat)
        }
        if !pausesSteps(of: actor, execution) {
            reportChange(of: execution.package, actor: actor)
        }
    }

    func reportChange(of package: FormID, actor: ReferenceKey) {
        if let package = attempt({ try store?.resolve(package).package }) {
            world?.reportProcedure(.change, actor: actor, package: package)
        }
    }

    /// Runs the end fragment when the package ended just now.
    func reportEnd(of actor: ReferenceKey, endedBefore: Bool) {
        guard
            !endedBefore, let execution = executions[actor], execution.isDone,
            let package = attempt({ try store?.resolve(execution.package).package })
        else { return }
        world?.reportProcedure(.end, actor: actor, package: package)
    }

    /// What only a loaded actor has ends when its cell unloads.
    func endTransientSteps(of actor: ReferenceKey) {
        movement.forget(actor)
        movement.drop(actor)
        endPursuit(of: actor)
        if let use = weaponUses.removeValue(forKey: actor) {
            _ = world?.packageAction(.endWeaponUse(use), actor: actor)
        }
        heldPositions[actor] = nil
        pausedSteps[actor] = nil
        keptSeats[actor] = nil
    }

    /// The actor stays seated when its next package uses the kept seat; otherwise it
    /// gets up through its exit idle before that package walks it on.
    func settleKeptSeat(of actor: ReferenceKey, next: PackageOverrideExecution?) {
        guard let seat = keptSeats.removeValue(forKey: actor) else { return }
        if next?.uses(seat) != true {
            world?.unseatPackageActor(actor, from: seat)
        }
    }

    /// The session side of the actor's current package.
    func session(for actor: ReferenceKey) -> PackageTreeSession? {
        // Reads through `self.runtime` in place: a `let` copy of the runtime retains
        // every table it holds.
        guard
            let world, let clock = world.packageClock,
            let current = runtime?.currentPackage(for: actor),
            let conditionFunctions = runtime?.conditionFunctions
        else { return nil }
        let execution = executions[actor].flatMap {
            $0.package == current.package.formID ? $0 : nil
        }
        var session = PackageTreeSession(
            world: world, actor: actor, aliasQuest: runtime?.holdingQuest(for: actor),
            package: current,
            values: execution?.values ?? PackageOverrideExecution.values(of: current),
            clock: clock,
            translation: store?.translation(of: current.definition.formID),
            conditionFunctions: conditionFunctions,
            makeContext: { [weak self] in
                self?.conditionContext(clock: clock) ?? world.packageConditionContext(clock: clock)
            }
        )
        session.guardWarnings = settings.guardWarnings
        session.sandboxSettings = settings.sandbox
        session.flightDistances = settings.flight
        return session
    }

    /// True while the actor's current package has the Ignore Combat flag, or came from
    /// its combat override list, which runs in place of combat.
    public func ignoresCombat(_ actor: ReferenceKey) -> Bool {
        runtime?.ignoresCombat(actor) ?? false
    }

    /// Picks the actor's package again and starts its tree from the root, as the AI
    /// readout's Reevaluate asks.
    func restart(_ actor: ReferenceKey) {
        runtime?.setSuspended(false, actor: actor)
        leaveExecution(of: actor)
        resume(actor)
    }

    /// Scene and alias walks take a free slot first, then the others in the order
    /// they asked, so no actor waits for ever.
    func retryWaitingMoves() {
        for (actor, points) in movement.queue(held: { runtime?.hold(for: $0) != nil }) {
            requestMove(actor, along: points)
        }
    }

    /// Starts the tree of the package picked just now. When it is the one that already runs, a
    /// walk that something else stopped is asked for again.
    func goOnWalking(_ actor: ReferenceKey) {
        syncExecution(actor)
        if executions[actor]?.runner.mover != nil {
            movement.walkOn(actor)
        }
    }

    /// A fight, a talk, or another act stopped the walk of a package that still runs.
    func noteHalt(of actor: ReferenceKey, reason: NPCMovementSettleReason) {
        guard reason == .halt else { return }
        let rider = mounts.first { $0.value == actor }?.key ?? actor
        movement.noteHalt(of: rider)
        if executions[rider]?.runner.mover == nil {
            forgetWalks(of: rider)
        }
    }

    /// Something other than the package walked the actor, so its steps test their places anew.
    func forgetWalks(of actor: ReferenceKey) {
        executions[actor]?.runner.forgetWalks()
    }

    func requestMove(_ actor: ReferenceKey, along points: [SIMD3<Float>]) {
        guard
            !isFallen(actor), !gettingOff.contains(actor), boardings[actor] == nil,
            !startsBoarding(actor)
        else {
            movement.queue(actor, along: points)
            return
        }
        movement.request(
            actor,
            along: points,
            execution: executions[actor],
            walker: mounts[actor] ?? actor
        )
    }
}
