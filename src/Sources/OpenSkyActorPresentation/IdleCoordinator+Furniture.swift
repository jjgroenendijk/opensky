// Furniture entry and exit idles, and dependent animated objects. An actor that sits plays
// the idle the `ActionActivate` tree picks for its marker and holds it. A dependent
// takes its owner's idle events, as the chopping block's executioner and guard take
// the prisoner's. See docs/skyrim/animation/idle-runtime.md.

public import OpenSkyConditions
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension IdleCoordinator {
    /// The tree the game picks a furniture entry idle from.
    static let furnitureEntryAction = "ActionActivate"

    /// How long an actor reads `GetSitting` 4 when its exit event was sent, but the length of
    /// the clip is not known and no graph event may ever end it.
    static let standUpSeconds: Float = 1

    /// The instant entry (docs/skyrim/world/furniture-instant-entry.md): the `ActionActivate`
    /// tree runs while `IsEnteringInteractionQuick` reads 1, and its idle seats the actor at
    /// once. Without an idle the actor is out of the furniture again, and this is false.
    public func enterFurnitureInstantly(_ actor: ReferenceKey, use: FurnitureUse) -> Bool {
        guard let store, let now = world?.idleAnimationTime else { return false }
        standingUntil[actor] = nil
        var entering = use
        entering.sitState = .loading
        entering.isQuickEntry = true
        furnitureUses[actor] = entering
        let roots = store.roots(underAction: Self.furnitureEntryAction)
        let selection = selector(for: actor).select(roots: roots)
        guard selection.chosen != nil else {
            furnitureUses[actor] = nil
            return false
        }
        play(selection, on: actor, source: Self.instantSource, now: now)
        entering.sitState = .sitting
        entering.isQuickEntry = false
        furnitureUses[actor] = entering
        return true
    }

    /// The entry idle is chosen when the walk to the marker starts, and its clips load on the
    /// way (docs/skyrim/world/furniture.md#arriving-at-a-place).
    @discardableResult
    public func planFurniture(_ actor: ReferenceKey, uses: [FurnitureUse]) -> FurnitureUse? {
        plannedEntries[actor] = nil
        for use in uses {
            let selection = entrySelection(of: actor, trying: use)
            guard let chosen = selection.chosen else { continue }
            plannedEntries[actor] = PlannedFurnitureEntry(use: use, selection: selection)
            world?.prepareFurniture(chosen.record.animationEvent, on: actor)
            return use
        }
        world?.prepareFurniture(nil, on: actor)
        return nil
    }

    /// Each of `uses` whose entry idle passes, with the motion of its clip. Nil while a motion
    /// still loads (docs/skyrim/world/furniture.md#the-entry-point).
    public func furnitureEntries(
        _ actor: ReferenceKey, uses: [FurnitureUse]
    ) -> [(use: FurnitureUse, motion: AnimationRootMotion?)]? {
        guard let store, let plans else { return [] }
        var entries: [(use: FurnitureUse, motion: AnimationRootMotion?)] = []
        var isLoading = false
        for use in uses {
            guard let chosen = entrySelection(of: actor, trying: use).chosen else { continue }
            // One fixed variant, because a new roll each time would load for ever.
            let state = plans.plan(for: planKey(
                store.withTreeFile(chosen), for: actor, variant: 0
            ))
            isLoading = isLoading || (state.plan == nil && state.failure == nil)
            entries.append((use, state.plan?.rootMotion))
        }
        return isLoading ? nil : entries
    }

    /// The idle the tree picks for an actor that gets ready to sit by `use`.
    private func entrySelection(of actor: ReferenceKey, trying use: FurnitureUse) -> IdleSelection {
        let current = furnitureUses[actor]
        defer { furnitureUses[actor] = current }
        var entering = use
        entering.sitState = .readyToSit
        furnitureUses[actor] = entering
        return selector(for: actor)
            .select(roots: store?.roots(underAction: Self.furnitureEntryAction) ?? [])
    }

    /// The idle planned for this entry, else the one the tree picks now.
    private func entrySelection(
        of actor: ReferenceKey, use: FurnitureUse, in store: IdleStore
    ) -> IdleSelection {
        if let planned = plannedEntries[actor], planned.use.isSameEntry(as: use) {
            return planned.selection
        }
        return selector(for: actor)
            .select(roots: store.roots(underAction: Self.furnitureEntryAction))
    }

    /// Plays the entry idle the `ActionActivate` tree picks while `actor` gets ready to
    /// sit, then marks it seated. An NPC whose sit idle still loads is `.loading` until it
    /// plays; the player and a bed or lean never are.
    @discardableResult
    public func enterFurniture(_ actor: ReferenceKey, use: FurnitureUse) -> IdleReport? {
        guard let store, let now = world?.idleAnimationTime else { return nil }
        standingUntil[actor] = nil
        refusedSeatEvents.remove(actor)
        var entering = use
        entering.sitState = .readyToSit
        furnitureUses[actor] = entering
        let selection = entrySelection(of: actor, use: use, in: store)
        let report = play(selection, on: actor, source: Self.furnitureEntrySource, now: now)
        let loads = report.failure == "loading" && actor != .player
            && use.animationType == Self.sitAnimationType
        // The graph's `idleChairSitting` or `idleBedSleeping` seats the actor. An entry
        // with no known length seats it at once, because no event may ever come.
        // An entry the graph refused is not sent again
        // (docs/skyrim/world/furniture.md#stuck-on-the-way-on-or-off).
        let entrySeconds = Self.exitSeconds(report)
        entering.isRefused = report.failure == Self.graphRefusal
        entering.sitState = loads || entering.isRefused
            ? .loading : entrySeconds == nil ? .sitting : .readyToSit
        furnitureUses[actor] = entering
        sittingBy[actor] = entrySeconds.map { now + $0 }
        return report
    }

    /// Plays the exit idle the `ActionActivate` tree picks once the actor reads
    /// `GetSitting` 4, which lasts until the exit clip ends. The idle conditions read `exit`
    /// only while the tree picks. See docs/skyrim/world/furniture.md#getting-up.
    @discardableResult
    public func leaveFurniture(_ actor: ReferenceKey, exit: FurnitureExit = .normal)
        -> IdleReport?
    {
        guard let use = furnitureUses[actor] else { return nil }
        plannedEntries[actor] = nil
        let isOnItsWay = use.sitState == .readyToStand && standingUntil[actor] != nil
        let now = world?.idleAnimationTime ?? 0
        furnitureUses[actor]?.sitState = .readyToStand
        furnitureUses[actor]?.exit = exit
        sittingBy[actor] = nil
        refusedSeatEvents.remove(actor)
        quickLeavers.remove(actor)
        furnitureUses[actor]?.isRefused = false
        instantExits[actor] = nil
        let report = playExit(exit, of: actor, now: now)
        furnitureUses[actor]?.exit = nil
        if exit != .instant, report?.chosen == nil || report?.failure == Self.graphRefusal {
            refusedSeatEvents.remove(actor)
            // A second hit asks again, but the way out that already plays goes on.
            if exit == .normal || !isOnItsWay {
                exitFailed(of: actor, isQuick: exit == .quick)
            }
            return report
        }
        // A loading exit plays when it arrives; the seat idle holds until then.
        if report?.failure == "loading" {
            standingUntil[actor] = now ... now + Self.exitLoadSeconds
            if exit == .quick {
                quickLeavers.insert(actor)
            }
            return report
        }
        let exitSeconds = report.flatMap(Self.exitSeconds)
        if exitSeconds == nil {
            stopSeatIdle(of: actor)
        }
        standingUntil[actor] = now ... now + (exitSeconds ?? Self.standUpSeconds)
        return report
    }

    private func playExit(
        _ exit: FurnitureExit, of actor: ReferenceKey, now: Float
    ) -> IdleReport? {
        guard let store else { return nil }
        let roots = store.roots(underAction: Self.furnitureEntryAction)
        let selection = selector(for: actor).select(roots: roots)
        if exit == .instant {
            instantExits[actor] = wholeMotion(of: selection, on: actor)
        }
        // Something else already moved an instant leaver, so only an idle picked for
        // that exit may play, not the clip that carries an actor out of its seat.
        guard exit != .instant || picksInstantExit(selection) else { return nil }
        // A second hit that finds nothing does not end the exit that plays.
        guard exit != .quick || selection.chosen != nil else { return nil }
        return play(selection, on: actor, source: Self.furnitureExitSource, now: now)
    }

    /// The motion of the picked idle's clip, when the clip is there.
    private func wholeMotion(
        of selection: IdleSelection, on actor: ReferenceKey
    ) -> AnimationRootMotion? {
        guard let chosen = selection.chosen, let store, let plans else { return nil }
        return plans.plan(for: planKey(store.withTreeFile(chosen), for: actor, variant: 0))
            .plan?.rootMotion
    }

    /// The whole motion of the idle the actor's instant exit picked
    /// (docs/skyrim/world/furniture.md#without-a-usable-exit).
    public func instantExitMotion(of actor: ReferenceKey) -> AnimationRootMotion? {
        instantExits[actor]
    }

    /// No exit idle passed, or the graph refused its event. After a hit the actor stays
    /// "getting off" until the furniture's time limit ends it; else it is taken off at once.
    private func exitFailed(of actor: ReferenceKey, isQuick: Bool) {
        standingUntil[actor] = nil
        guard !isQuick else {
            refusedSeatEvents.insert(actor)
            return
        }
        leaveFurniture(actor, exit: .instant)
        forgetFurniture(actor)
    }

    /// The actor uses no furniture any more, with no stand-up time and no exit clip to wait
    /// for (docs/skyrim/scripting/condition-functions-states.md#rest-and-furniture).
    public func forgetFurniture(_ actor: ReferenceKey) {
        if isExitLoading(actor) {
            stopSeatIdle(of: actor)
        }
        furnitureUses[actor] = nil
        plannedEntries[actor] = nil
        sittingBy[actor] = nil
        standingUntil[actor] = nil
        refusedSeatEvents.remove(actor)
        quickLeavers.remove(actor)
    }

    /// The actor's idle and furniture end, a waiting idle too, with no exit clip.
    public func startAnew(_ actor: ReferenceKey) {
        endIdle(of: actor)
        sessions[actor] = nil
        savedPlays[actor] = nil
        forgetFurniture(actor)
    }

    /// How long a loading exit idle may take before the actor just stands.
    static let exitLoadSeconds: Float = 3
    static let furnitureEntrySource = "furniture"
    static let furnitureExitSource = "furniture exit"
    static let graphRefusal = "the graph refused the event"

    /// Whether the actor's exit idle has not begun, so it has not left the seat yet: the idle
    /// still loads, or a hit found no exit.
    public func isExitLoading(_ actor: ReferenceKey) -> Bool {
        furnitureUses[actor]?.sitState == .readyToStand
            && (sessions[actor]?.waiting?.source == Self.furnitureExitSource
                || refusedSeatEvents.contains(actor))
    }

    /// Whether the actor's entry idle still loads, so it has not left its place yet.
    public func isEntryLoading(_ actor: ReferenceKey) -> Bool {
        furnitureUses[actor] != nil
            && sessions[actor]?.waiting?.source == Self.furnitureEntrySource
    }

    func skeletonPath(of actor: ReferenceKey) -> String? {
        actorPlayback(actor)?.clip.skeletonMeshPath
            ?? (actor == .player ? Self.playerSkeletonPath : nil)
    }

    /// The report of an entry or exit whose event the graph would not take now.
    func refusal(
        of chosen: ResolvedRecord<IdleAnimation>, by selection: IdleSelection, source: String,
        on actor: ReferenceKey
    ) -> IdleReport? {
        guard refusesSeatEvent(chosen.record.animationEvent, source: source, on: actor) else {
            return nil
        }
        if source == Self.furnitureExitSource {
            refusedSeatEvents.insert(actor)
        }
        return record(.refused(chosen, by: selection, source: source, on: actor))
    }

    /// Whether the actor's own graph has no way to take the entry or exit event now.
    private func refusesSeatEvent(
        _ event: String?, source: String, on actor: ReferenceKey
    ) -> Bool {
        guard
            source == Self.furnitureEntrySource || source == Self.furnitureExitSource,
            let world, world.runsOwnGraph(actor), let event, !event.isEmpty
        else { return false }
        return !world.idleEventWouldBeTaken(event, on: actor)
    }

    /// An entry that waited for its load and was then refused stays on its way, until the time
    /// limit of the furniture ends it.
    func entryArrived(_ report: IdleReport) {
        guard
            report.source == Self.furnitureEntrySource, report.failure == Self.graphRefusal
        else { return }
        furnitureUses[report.actor]?.sitState = .readyToSit
    }

    /// An exit idle that waited for its load times the stand-up once it plays.
    func exitArrived(_ report: IdleReport, now: Float) {
        guard
            report.source == Self.furnitureExitSource,
            furnitureUses[report.actor]?.sitState == .readyToStand
        else { return }
        guard report.failure != Self.graphRefusal else {
            exitFailed(of: report.actor, isQuick: quickLeavers.contains(report.actor))
            return
        }
        guard let seconds = Self.exitSeconds(report) else {
            stopSeatIdle(of: report.actor)
            return
        }
        standingUntil[report.actor] = now ... now + seconds
    }

    /// Runs the furniture action the response files give `name`, if any. Returns the
    /// response that changed the actor's sit state.
    @discardableResult
    public func respondToFurnitureEvent(
        _ name: String, from actor: ReferenceKey
    ) -> FurnitureResponse? {
        guard
            let action = responses.action(for: name, isPlayer: actor == .player),
            let response = FurnitureResponse(action: action),
            let next = response.sitState(after: furnitureUses[actor]?.sitState ?? .notSitting)
        else { return nil }
        sittingBy[actor] = nil
        guard next == .notSitting else {
            furnitureUses[actor]?.sitState = next
            return response
        }
        standingUntil[actor] = nil
        furnitureUses[actor] = nil
        return response
    }

    private static func exitSeconds(_ report: IdleReport) -> Float? {
        report.failure == nil && report.seconds.isFinite && report.seconds > 0 ? report
            .seconds : nil
    }

    private static let isExitingInstant: UInt16 = 637

    /// Whether the picked idle asks for `IsExitingInstant`, as `IdleForceDefaultState` does.
    private func picksInstantExit(_ selection: IdleSelection) -> Bool {
        selection.chosen?.record.conditions
            .contains { $0.functionIndex == Self.isExitingInstant } ?? false
    }

    private func stopSeatIdle(of actor: ReferenceKey) {
        endIdle(of: actor)
        sessions[actor]?.playing = nil
        sessions[actor]?.waiting = nil
    }

    /// How the clip `actor` plays now moves its root, and the seconds into the clip.
    public func rootMotion(of actor: ReferenceKey)
        -> (motion: AnimationRootMotion, elapsed: Float)?
    {
        guard
            let playing = sessions[actor]?.playing,
            let motion = playing.rootMotion,
            let now = world?.idleAnimationTime
        else { return nil }
        return (motion, now - playing.start)
    }

    /// Whether the idle `actor` plays now is a seat's own entry, loop, or exit clip, not
    /// one a script or a package played over the seat.
    public func playsSeatIdle(_ actor: ReferenceKey) -> Bool {
        sessions[actor]?.playing?.source.hasPrefix("furniture") ?? false
    }

    /// The actor's last idle play: what it chose and why nothing played, if nothing did.
    public func lastReport(of actor: ReferenceKey) -> IdleReport? {
        reports[actor]
    }

    /// Who sits where, for every condition context: `GetSitting` in a quest, a topic, or
    /// `Actor.GetSitState`, not only in the idle trees.
    public var furnitureResolution: FurnitureConditionResolution {
        FurnitureConditionResolution(
            uses: furnitureUses, records: furnitureRecords, isAvailable: true
        )
    }

    public func recordFurniture(_ actor: ReferenceKey, use: FurnitureUse?) {
        furnitureRecords[actor] = use
    }

    /// xEdit's furniture animation enum: 1 sit.
    static let sitAnimationType: UInt32 = 1

    /// A loading sit becomes seated once its idle plays; a stand-up ends on time.
    func advanceSitStates(now: Float) {
        for (actor, use) in furnitureUses where use.sitState == .loading && !use.isRefused {
            if sessions[actor]?.playing != nil {
                furnitureUses[actor]?.sitState = .sitting
            }
        }
        // An entry whose graph sent no sit event is seated when its clip is over.
        for (actor, time) in sittingBy where now >= time {
            sittingBy[actor] = nil
            if furnitureUses[actor]?.sitState == .readyToSit {
                furnitureUses[actor]?.sitState = .sitting
            }
        }
        // A clock that went back, such as after a load, also ends the stand-up.
        for (actor, span) in standingUntil where now >= span.upperBound || now < span.lowerBound {
            standingUntil[actor] = nil
            if isExitLoading(actor) {
                stopSeatIdle(of: actor)
            }
            if furnitureUses[actor]?.sitState == .readyToStand {
                furnitureUses[actor] = nil
            }
        }
    }

    public func addDependent(_ dependent: ReferenceKey, of owner: ReferenceKey) {
        guard dependent != owner, dependents[owner]?.contains(dependent) != true else { return }
        dependents[owner, default: []].append(dependent)
    }

    public func removeDependent(_ dependent: ReferenceKey, of owner: ReferenceKey) {
        dependents[owner]?.removeAll { $0 == dependent }
        if dependents[owner]?.isEmpty == true {
            dependents[owner] = nil
        }
    }

    /// The owner and every dependent below it, each once, owner first.
    func withDependents(_ owner: ReferenceKey) -> [ReferenceKey] {
        var order: [ReferenceKey] = []
        var pending = [owner]
        while let next = pending.first {
            pending.removeFirst()
            guard !order.contains(next) else { continue }
            order.append(next)
            pending += dependents[next] ?? []
        }
        return order
    }
}

/// The entry idle chosen when the walk to a seat started.
struct PlannedFurnitureEntry {
    let use: FurnitureUse
    let selection: IdleSelection
}

extension FurnitureUse {
    /// Whether both use the same marker of the same furniture from the same side.
    fileprivate func isSameEntry(as other: FurnitureUse) -> Bool {
        furniture == other.furniture && entry == other.entry
            && animationType == other.animationType
    }
}

extension IdleReport {
    /// The seat's graph takes no such event.
    static func refused(
        _ chosen: ResolvedRecord<IdleAnimation>, by selection: IdleSelection, source: String,
        on actor: ReferenceKey
    ) -> Self {
        Self(
            actor: actor, source: source, trace: selection.trace,
            chosen: chosen.record.editorID, plan: nil, seconds: 0,
            failure: IdleCoordinator.graphRefusal
        )
    }
}
