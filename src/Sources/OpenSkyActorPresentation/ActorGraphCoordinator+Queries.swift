// What the drive, Papyrus, and the conditions ask of a running actor graph.

public import OpenSkyBehavior
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension ActorGraphCoordinator {
    /// The drive's locomotion state. A change raises its events on the next step.
    public func setMotion(_ motion: ActorGraphMotion, for actor: ReferenceKey) {
        var motion = motion
        motion.isSneaking = motion.isSneaking || packageSneaking.contains(actor)
        motions[actor] = motion
        running[actor]?.motion = motion
    }

    public func setSneaking(_ sneaks: Bool, for actor: ReferenceKey) {
        if sneaks {
            packageSneaking.insert(actor)
        } else {
            packageSneaking.remove(actor)
        }
        var motion = motions[actor] ?? .still
        motion.isSneaking = sneaks
        setMotion(motion, for: actor)
    }

    /// Crouches a standing actor for one step of its graph, or stands any other up. The next
    /// step corrects the stance (docs/skyrim/scripting/papyrus-actor-natives.md#startsneaking).
    public func toggleSneakOnce(_ actor: ReferenceKey) {
        guard
            let entry = running[actor], !entry.isLent, entry.rate != .stopped,
            !entry.isSynced
        else { return }
        let isUp = !(entry.sneakOnce ?? entry.shown.isSneaking) && !entry.shown.isSprinting
        entry.sneakOnce = isUp
    }

    /// The drive's sneak state, or a package's sneak stance before the drive set one. A
    /// stance that a script gave for one step comes first.
    public func isSneaking(_ actor: ReferenceKey) -> Bool {
        running[actor]?.sneakOnce
            ?? motions[actor]?.isSneaking ?? packageSneaking.contains(actor)
    }

    /// Whether the actor's running graph sprints, after its last update.
    public func isSprinting(_ actor: ReferenceKey) -> Bool {
        running[actor]?.shown.isSprinting ?? false
    }

    /// Raises `event` on the actor's graph. False when it runs none or lacks the event.
    /// An arriving actor stops before its furniture entry plays
    /// (docs/skyrim/world/furniture.md#arriving-at-the-seat), so while the graph still walks after
    /// the drive stopped, the event waits for the update after `moveStop`.
    @discardableResult
    public func raise(_ event: String, on actor: ReferenceKey) -> Bool {
        guard let entry = running[actor], !SyncedActionRefusal.refuses(
            event,
            isSynced: entry.isSynced,
            inPair: true
        ) else {
            return false
        }
        guard entry.shown.isMoving, !entry.gait.shown(entry.motion).isMoving else {
            return entry.instance.raiseEvent(named: event)
        }
        guard entry.instance.declaresEvent(named: event) else { return false }
        entry.afterStop.append(event)
        return true
    }

    /// The graph goes on moving or turning after its idle stopped at once.
    public func resumeAfterInstantStop(_ actor: ReferenceKey) {
        guard let entry = running[actor] else { return }
        entry.actionAfterStop = .afterInstantStop(
            locomotion: entry.instance.variable(named: ActorGraphNames.syncIdleLocomotion)?
                .intValue,
            turn: entry.instance.variable(named: ActorGraphNames.syncTurnState)?.intValue
        )
    }

    /// True as well for an actor this coordinator has not seen yet.
    public func isStarting(_ actor: ReferenceKey) -> Bool {
        isEnabled && running[actor] == nil && !graphless.contains(actor)
    }

    public func handled(_ event: String, on actor: ReferenceKey) -> Bool? {
        guard let entry = running[actor] else { return false }
        guard !entry.afterStop.contains(event) else { return nil }
        return entry.instance.handledEvent(named: event)
    }

    public func wouldTake(_ event: String, on actor: ReferenceKey) -> Bool {
        running[actor]?.instance.wouldTakeEvent(named: event) ?? false
    }

    public func variable(named name: String, on actor: ReferenceKey) -> BehaviorVariableValue? {
        running[actor]?.instance.variable(named: name)
    }

    public func seconds(
        until mark: String, after event: String, on actor: ReferenceKey
    ) -> Float? {
        running[actor]?.instance.seconds(until: mark, after: event)
    }

    public func takeRootTravel(of actor: ReferenceKey, collecting: Bool) -> GraphRootTravel? {
        guard let entry = running[actor] else { return nil }
        let travel = entry.rootTravel ?? .zero
        entry.rootTravel = collecting ? .zero : nil
        return travel
    }

    @discardableResult
    public func setVariable(
        _ value: BehaviorVariableValue, named name: String, on actor: ReferenceKey
    ) -> Bool {
        running[actor]?.instance.setVariable(value, named: name) ?? false
    }

    /// The graph the actor runs, whose placement and variables its sub-graphs read.
    public func instance(of actor: ReferenceKey) -> BehaviorGraphInstance? {
        running[actor]?.instance
    }

    /// Where the actor's graph publishes its pose; an armour addon's graph moves bones there.
    public func pose(of actor: ReferenceKey) -> SkinnedPoseBuffer? {
        running[actor]?.pose
    }

    /// Every running graph's variables, the last ones of a corpse and a rider, and the
    /// player's, for the condition functions.
    public func variableResolution(player: BehaviorVariableStore?) -> GraphVariableResolution {
        var graphs: [ReferenceKey: any GraphVariableReading] = lastVariables
            .mapValues(ActorGraphVariables.init(store:))
        for (actor, entry) in running {
            graphs[actor] = ActorGraphVariables(store: entry.instance.variables)
        }
        graphs[.player] = player.map(ActorGraphVariables.init(store:))
        return GraphVariableResolution(graphs: graphs)
    }

    /// Hands the actor's graph to the player's mount drive, which steps it until
    /// `giveBack`. Nil when the actor runs no graph.
    public func lend(_ actor: ReferenceKey) -> ActorGraphLoan? {
        guard let entry = running[actor] else { return nil }
        entry.isLent = true
        return ActorGraphLoan(instance: entry.instance, pose: entry.pose)
    }

    /// The coordinator steps the graph again, from the actor's drive.
    public func giveBack(_ actor: ReferenceKey) {
        guard let entry = running[actor], entry.isLent else { return }
        entry.isLent = false
        entry.lastFeet = nil
        entry.lastRotation = nil
        // The ridden graph may be left moving: stop events return it to the drive's state.
        entry.shown = ActorGraphMotion(isMoving: true, isSprinting: true, isInCombatStance: true)
        entry.motion = motions[actor] ?? .still
        entry.gait = ActorGraphGait()
    }
}

/// A graph lent to the player's mount drive, and the pose buffer its playback draws.
public struct ActorGraphLoan {
    public let instance: BehaviorGraphInstance
    public let pose: SkinnedPoseBuffer
}

extension ActorGraphCoordinator {
    func stopAll() {
        for key in running.keys.sorted() {
            stop(key)
        }
        lastVariables = [:]
    }

    /// A graph that runs again, or an actor that unloads, needs no last variables.
    func dropLastVariables(of running: Set<ReferenceKey>) {
        for key in lastVariables.keys where running.contains(key) || actorPlayback(key) == nil {
            lastVariables[key] = nil
        }
    }
}
