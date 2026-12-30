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

    /// How long an actor reads `GetSitting` 4 after it gets up when no exit idle plays.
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

    /// Plays the entry idle the `ActionActivate` tree picks while `actor` gets ready to
    /// sit, then marks it seated. An NPC whose sit idle still loads reads `GetSitting` 1
    /// until it plays; the player and a bed or lean never do (CK wiki "GetSitting").
    @discardableResult
    public func enterFurniture(_ actor: ReferenceKey, use: FurnitureUse) -> IdleReport? {
        guard let store, let now = world?.idleAnimationTime else { return nil }
        standingUntil[actor] = nil
        refusedSeatEvents.remove(actor)
        var entering = use
        entering.sitState = .readyToSit
        furnitureUses[actor] = entering
        let roots = store.roots(underAction: Self.furnitureEntryAction)
        let selection = selector(for: actor).select(roots: roots)
        let report = play(selection, on: actor, source: Self.furnitureEntrySource, now: now)
        let loads = report.failure == "loading" && actor != .player
            && use.animationType == Self.sitAnimationType
        // The graph's `idleChairSitting` or `idleBedSleeping` seats the actor. An entry
        // with no known length seats it at once, because no event may ever come.
        // An entry the graph refused stays on its way, and `advanceSitStates` tries again.
        let entrySeconds = Self.exitSeconds(report)
        let seatsAtOnce = entrySeconds == nil && report.failure != Self.graphRefusal
        entering.sitState = loads ? .loading : seatsAtOnce ? .sitting : .readyToSit
        furnitureUses[actor] = entering
        sittingBy[actor] = entrySeconds.map { now + $0 }
        return report
    }

    /// Plays the exit idle the `ActionActivate` tree picks once the actor reads
    /// `GetSitting` 4. The actor reads 4 until the exit clip ends, or for
    /// `standUpSeconds` when no exit idle plays; then the seat idle just stops.
    /// The idle conditions read `exit` only while the tree picks.
    @discardableResult
    public func leaveFurniture(_ actor: ReferenceKey, exit: FurnitureExit = .normal)
        -> IdleReport?
    {
        guard furnitureUses[actor] != nil else { return nil }
        let now = world?.idleAnimationTime ?? 0
        furnitureUses[actor]?.sitState = .readyToStand
        furnitureUses[actor]?.exit = exit
        defer { furnitureUses[actor]?.exit = nil }
        sittingBy[actor] = nil
        refusedSeatEvents.remove(actor)
        let report = store.flatMap { store -> IdleReport? in
            let roots = store.roots(underAction: Self.furnitureEntryAction)
            let selection = selector(for: actor).select(roots: roots)
            // Something else already moved an instant leaver, so only an idle picked for
            // that exit may play, not the clip that carries an actor out of its seat.
            guard exit != .instant || picksInstantExit(selection) else { return nil }
            return play(selection, on: actor, source: Self.furnitureExitSource, now: now)
        }
        // The actor stays "getting off" until the furniture's time limit ends it.
        if report?.failure == Self.graphRefusal {
            standingUntil[actor] = nil
            return report
        }
        // A loading exit plays when it arrives; the seat idle holds until then.
        if report?.failure == "loading" {
            standingUntil[actor] = now ... now + Self.exitLoadSeconds
            return report
        }
        let exitSeconds = report.flatMap(Self.exitSeconds)
        if exitSeconds == nil {
            stopSeatIdle(of: actor)
        }
        standingUntil[actor] = now ... now + (exitSeconds ?? Self.standUpSeconds)
        return report
    }

    /// The actor uses no furniture any more, with no stand-up time and no exit clip to wait
    /// for (docs/skyrim/scripting/condition-functions-states.md#rest-and-furniture).
    public func forgetFurniture(_ actor: ReferenceKey) {
        if isExitLoading(actor) {
            stopSeatIdle(of: actor)
        }
        furnitureUses[actor] = nil
        sittingBy[actor] = nil
        standingUntil[actor] = nil
        refusedSeatEvents.remove(actor)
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
    /// still loads, or the graph refused it.
    public func isExitLoading(_ actor: ReferenceKey) -> Bool {
        furnitureUses[actor]?.sitState == .readyToStand
            && (sessions[actor]?.waiting?.source == Self.furnitureExitSource
                || refusedSeatEvents.contains(actor))
    }

    /// Whether the actor's own graph has no way to take the entry or exit event now.
    func refusesSeatEvent(
        _ event: String?, source: String, on actor: ReferenceKey
    ) -> Bool {
        guard
            source == Self.furnitureEntrySource || source == Self.furnitureExitSource,
            let world, world.runsOwnGraph(actor), let event, !event.isEmpty
        else { return false }
        return !world.idleEventWouldBeTaken(event, on: actor)
    }

    /// Tries each refused entry again (docs/skyrim/world/furniture.md#stuck-on-the-way-on-or-off).
    private func retryRefusedEntries() {
        for actor in refusedSeatEvents.sorted() {
            guard let use = furnitureUses[actor] else {
                refusedSeatEvents.remove(actor)
                continue
            }
            switch use.sitState {
            case .readyToSit, .loading: enterFurniture(actor, use: use)
            case .readyToStand: continue
            default: refusedSeatEvents.remove(actor)
            }
        }
    }

    /// An exit idle that waited for its load times the stand-up once it plays.
    func exitArrived(_ report: IdleReport, now: Float) {
        guard
            report.source == Self.furnitureExitSource,
            furnitureUses[report.actor]?.sitState == .readyToStand
        else { return }
        guard report.failure != Self.graphRefusal else {
            standingUntil[report.actor] = nil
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
        retryRefusedEntries()
        for (actor, use) in furnitureUses where use.sitState == .loading {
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
