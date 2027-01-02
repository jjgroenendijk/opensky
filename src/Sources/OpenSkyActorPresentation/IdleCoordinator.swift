// The shell of the idle runtime: sends sandboxing actors to free idle markers,
// runs the selector on arrival, plays the clip, and shows the prop. The rules
// live in `IdleCore` and `IdleSelector`. See docs/skyrim/animation/idle-runtime.md.

public import OpenSkyBehavior
public import OpenSkyConditions
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyRuntimeState
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface
import simd

/// What the idle coordinator reads from the session.
@MainActor
public protocol IdleWorld: AnyObject {
    /// Every resident REFR, or nil when no cell is streamed.
    func idleReferencePlacements() -> [IdleReferencePlacement]?
    func idleActors() -> [IdleActorPresence]
    /// The live state one condition list reads; the coordinator sets the subject.
    func idleConditionContext() -> ConditionContext
    /// Advances on every state write, so a shared context is rebuilt after one.
    var idleStateSequence: UInt64 { get }
    /// Whether the actor runs its own behavior graph, without building a condition context.
    func runsOwnGraph(_ actor: ReferenceKey) -> Bool
    /// The behavior file whose idle trees the actor uses; nil finds no idle.
    func rootBehavior(of actor: ReferenceKey) -> String?
    /// The project whose animation data moves the actor, such as `defaultmale`.
    func animationProject(of actor: ReferenceKey) -> String?
    /// Whether the actor will run its own graph, which is not up yet. False for the rider of
    /// a vehicle, which has none.
    func isGraphStarting(_ actor: ReferenceKey) -> Bool
    /// Whether a loading screen covers the world, so actors may still be on their way.
    var isIdleWorldCovered: Bool { get }
    /// The clock actor clips play on; nil without a renderer.
    var idleAnimationTime: Float? { get }
    /// A real-time clock in seconds that keeps running in menus; nil without a renderer.
    var idleRealSeconds: Double? { get }
    /// Walks the actor to the exact place of a marker, where it faces `heading`. Within
    /// `radius` it may stop when something blocks it.
    func walkActor(
        _ actor: ReferenceKey, to point: SIMD3<Float>, heading: Float, within radius: Float
    ) -> NPCMoveCommandResult
    /// Turns a standing actor towards `heading` and returns how far it still has to turn,
    /// in radians. Nil when it cannot turn at all, such as a vehicle's rider.
    func turnActor(_ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float)
        -> Float?
    /// Replaces the animation objects on the actor. It rebuilds no cell.
    func setProps(_ props: [ActorPropAttachment], on actor: ReferenceKey)
    /// Sends an idle's event to an actor that runs its own behavior graph. `state` is the
    /// graph state the event enters, when the graph walk found it. False when no graph took it.
    func raiseIdleEvent(_ name: String, state: String?, on actor: ReferenceKey) -> Bool
    /// Loads the clips of the idle that `event` starts, those of an instant furniture entry
    /// before all others. True when the graph has them, or the actor runs none.
    func prepareIdle(_ event: String, isInstantEntry: Bool, on actor: ReferenceKey) -> Bool
    /// Loads the clips of the furniture entry `event` starts; nil lets them go.
    func prepareFurniture(_ event: String?, on actor: ReferenceKey)
    /// The actor's idle stopped, at once or at its own end, so its clips may go.
    func idleStopped(on actor: ReferenceKey, isInstant: Bool)
    /// Whether an active node of the actor's graph has a transition on the event now.
    func idleEventWouldBeTaken(_ name: String, on actor: ReferenceKey) -> Bool
    /// Each clip annotation an idle passes, in the order the clip passes them.
    func idleAnimationEvent(_ name: String, on actor: ReferenceKey)
    /// Where an actor of a pair stands now, or nil.
    func pairedActorPose(of actor: ReferenceKey) -> PairedActorPose?
    func placePairedActor(_ actor: ReferenceKey, at pose: PairedActorPose)
    /// How the synchronized clip the actor's graph runs brings it to the mark, or nil.
    func synchronizedMark(of actor: ReferenceKey) -> BehaviorSynchronizedMark?
    /// The half of a synchronized clip the actor's graph would start on the event; nil when it
    /// would start none.
    func pairedHalf(onEvent name: String, of actor: ReferenceKey) -> BehaviorSynchronizedMark?
    /// Whether the actor's body, turned as it is, has room at `mark` and on the way there.
    func hasRoom(for actor: ReferenceKey, at mark: PairedActorPose) -> Bool
    /// Keeps the actor's synchronized clips on their first pose while `hold` is true.
    func holdSynchronizedClips(_ hold: Bool, of actor: ReferenceKey)
    /// Ends a playing kill cam at once, as a paired clip that stops early does.
    func cancelKillCam()
    /// The pair ended: each tilt axis the actor's race does not tilt becomes 0.
    func endPairedTilt(of actor: ReferenceKey)
    /// A kill-move hold ran out with a death tried: the actor dies now.
    func killHeldActor(_ actor: ReferenceKey, killer: ReferenceKey?)
    /// A bool variable of the actor's own graph; false without one.
    func idleGraphFlag(_ name: String, on actor: ReferenceKey) -> Bool
}

extension IdleWorld {
    public var isIdleWorldCovered: Bool {
        false
    }
}

/// What the idle coordinator is built from.
public struct IdleSessionData {
    public let store: IdleStore
    public let files: any GameFileSource
    public let clips: ActorClipLoader
    /// The condition functions idle conditions run on.
    public let conditionFunctions: ConditionFunctionRegistry
    /// Where plans load; nil runs them on the shared queue.
    public let planWorker: (any AssetLoadWorking<IdlePlanKey, IdlePlaybackPlan>)?
    /// Where animation objects load; nil reads them on the shared queue.
    public var objectWorker: (any AssetLoadWorking<AnimationObjectKey, IdleProp>)?
    /// The arrival radius and the pause between idles.
    public let markerSettings: IdleMarkerSettings
    /// The response files of the load order.
    public let responses: ActorResponses

    public init(
        store: IdleStore,
        files: any GameFileSource,
        clips: ActorClipLoader,
        conditionFunctions: ConditionFunctionRegistry,
        planWorker: (any AssetLoadWorking<IdlePlanKey, IdlePlaybackPlan>)? = nil,
        markerSettings: IdleMarkerSettings = .vanilla,
        responses: ActorResponses = .empty
    ) {
        self.store = store
        self.responses = responses
        self.markerSettings = markerSettings
        self.conditionFunctions = conditionFunctions
        self.files = files
        self.clips = clips
        self.planWorker = planWorker
    }
}

extension IdleSessionData {
    /// The loader of idle plans, on the session's worker or a serial one.
    func planLoader() -> IdlePlanLoader {
        let load = IdlePlaybackResolver.planLoad(
            files: files,
            animatedObjects: store.animatedObjects
        )
        return IdlePlanLoader(worker: planWorker ?? SerialAssetLoadWorker(load: load))
    }
}

/// What the response files change for the player, and for every other actor.
private struct ActorResponseChanges {
    let player: ResponseEventChanges
    let actor: ResponseEventChanges

    init(_ responses: ActorResponses) {
        player = responses.eventChanges(isPlayer: true)
        actor = responses.eventChanges(isPlayer: false)
    }
}

@MainActor
public final class IdleCoordinator {
    /// Each actor's animation playback; the composition root answers it from the streamer.
    public var actorPlayback: (ReferenceKey) -> ActorAnimationPlayback? = { _ in nil }
    /// Each idle that starts on any actor, by its editor ID.
    public var idleStarted: (String) -> Void = { _ in }
    var lastProcedures: [ReferenceKey: PackageProcedureKind] = [:]
    struct Session {
        var marker: IdleMarkerPlacement?
        var arrived = false
        var faced = false
        /// The package whose idle list this actor plays, while it has no marker.
        var packageList: FormID?
        var nextEntry = 0
        var played: Set<ResolvedFormID> = []
        var reselectAt: Float = 0
        var playing: Playing?
        /// The chosen idle while its plan or clip loads; it plays when both arrive.
        var waiting: Waiting?
        /// A script's idle beside a pending instant furniture entry, which goes first.
        var scripted: SavedIdlePlay?
        /// The idle a save keeps while `playing` or `waiting` holds it.
        var savedPlay: SavedIdlePlay?
    }

    struct Waiting {
        let selection: IdleSelection
        let source: String
        let timer: Float?
        var variant = 0
    }

    struct Playing {
        let clip: ActorAnimationClip
        let start: Float
        /// Infinite while a looping state holds until another idle replaces it.
        let end: Float
        /// What the state sends when another idle replaces it before it ends.
        var exitEvents: [String] = []
        /// When a held idle's current loop ends and its annotations repeat.
        var loopEnd: Float?
        /// The playback the clip went to; a cell rebuild replaces it. Nil for the player,
        /// who has none, so only the events play.
        var playback: ObjectIdentifier?
        /// Annotations still to send, as absolute animation times.
        var events: [IdleAnimationEvent] = []
        /// The clip's annotations and triggers inside one loop, which a held idle repeats.
        var marks: [IdleAnimationEvent] = []
        /// Clips still to play after this one, in order.
        var followUps: [Segment] = []
        /// The last clip of the chain holds until another idle replaces it.
        var holdsLast = false
        /// The actor's own graph plays the clips and sends their annotations.
        var throughGraph = false
        /// How the clip moves the actor's root; only a first segment carries one.
        var rootMotion: AnimationRootMotion?
        /// The event that starts the idle in the actor's graph.
        var graphEvent: String?
        /// Who played the idle, such as "furniture" for a seat's own clip.
        var source = ""
        /// The actor stood while the idle played, so a later walk is a new move.
        var stoodStill = false

        /// A held idle that no graph has yet goes to the graph once it runs.
        var canHandOver: Bool {
            !throughGraph && (!end.isFinite || holdsLast) && graphEvent != nil
        }
    }

    /// One loaded clip of an idle's chain and the triggers its generator raises.
    struct Segment {
        let clip: ActorAnimationClip
        let triggers: [BehaviorClipTriggerEvent]
    }

    public let store: IdleStore?
    let plans: IdlePlanLoader?
    let objects: AnimationObjectLedger?
    let clips: ActorClipLoader?
    var sessions: [ReferenceKey: Session] = [:]
    /// Whether the last idle that started sent its event to a graph that took it.
    var lastStartRaised = false
    /// Where each actor's graph is after its last idle, so the next event starts there.
    var positions: [ReferenceKey: BehaviorStatePosition] = [:]
    /// Actors on a furniture marker, for the furniture condition functions.
    var furnitureUses: [ReferenceKey: FurnitureUse] = [:] {
        didSet { seatedCollision.note(from: oldValue, to: furnitureUses) }
    }

    /// The food of each actor whose meal has not ended.
    var meals: [ReferenceKey: UsedItemResolution] = [:]
    /// The eating actors whose idle played.
    var fedActors: Set<ReferenceKey> = []

    /// Furniture a sit step heads for before the actor sits, such as a dragon's perch.
    var furnitureRecords: [ReferenceKey: FurnitureUse] = [:]

    /// Which actors sit, for their collision.
    public private(set) var seatedCollision = SeatedCollisionLedger()
    /// When each actor that gets up from furniture stops reading `GetSitting` 4.
    var standingUntil: [ReferenceKey: ClosedRange<Float>] = [:]
    /// When each actor on its way into furniture counts as seated without a sit event.
    var sittingBy: [ReferenceKey: Float] = [:]
    /// Actors whose graph refused the event of their exit.
    var refusedSeatEvents: Set<ReferenceKey> = []
    /// The whole motion of the idle each actor's last instant exit picked.
    var instantExits: [ReferenceKey: AnimationRootMotion] = [:]
    var plannedEntries: [ReferenceKey: PlannedFurnitureEntry] = [:]
    /// Actors whose exit idle still loads after a hit.
    var quickLeavers: Set<ReferenceKey> = []
    /// Which engine action each graph event asks for.
    public var responses: ActorResponses {
        didSet { responseChanges = ActorResponseChanges(responses) }
    }

    private var responseChanges: ActorResponseChanges
    /// Actors that take each owner's idle events too, in the order they were added.
    var dependents: [ReferenceKey: [ReferenceKey]] = [:]
    /// The paired animations playing now, oldest first.
    public internal(set) var pairs: [PairedAnimationPlay] = []
    public internal(set) var killMoveHolds: [ReferenceKey: KillMoveHold] = [:]
    var lastHoldTime: Float?
    /// Actors sent `PairEnd` whose graph has not yet shown whether it handled it.
    /// The last swing that asked for a kill move and started none, for the readout.
    public internal(set) var lastKillMoveMiss: KillMoveMiss?
    var reports: [ReferenceKey: IdleReport] = [:]
    /// Idles a save kept, played again once their actor is loaded.
    var savedPlays: [ReferenceKey: SavedIdlePlay] = [:]
    let markerClaims = IdleCoordinator.IdleMarkerClaims()
    /// The world context one `advance` shares between its actors.
    var passContext: (sequence: UInt64, context: ConditionContext)?
    var isAdvancing = false
    var usesIdleMarkers = true
    /// The player has no playback, so a player idle only times its events with this rig.
    static var playerSkeletonPath: String {
        ActorClipLoader.playerSkeletonPath
    }

    /// The event that returns a graph from a held idle, as `Debug.SendAnimationEvent` sends it.
    static let defaultStateEvent = "IdleForceDefaultState"
    let random: (Int) -> Int

    weak let world: (any IdleWorld)?
    let conditionFunctions: ConditionFunctionRegistry
    let markerSettings: IdleMarkerSettings

    public init(
        random: ((Int) -> Int)? = nil,
        world: (any IdleWorld)?,
        data: IdleSessionData?
    ) {
        let stream = RandomStream(seed: 0x4944_4C45)
        self.random = random ?? { stream.int(below: max($0, 1)) }
        self.world = world
        store = data?.store
        clips = data?.clips
        conditionFunctions = data?.conditionFunctions ?? ConditionFunctionRegistry()
        markerSettings = data?.markerSettings ?? .vanilla
        responses = data?.responses ?? .empty
        responseChanges = ActorResponseChanges(responses)
        markerClaims.arrivalRadius = markerSettings.arrivalRadius
        plans = data?.planLoader()
        objects = data?.animationObjects()
    }

    /// Takes finished idle plans in. The frame calls it at its asset drain point.
    public func drainLoads() {
        plans?.drain()
        refreshObjects()
    }

    public func advance() {
        guard let world, let store, let now = world.idleAnimationTime else { return }
        isAdvancing = true
        defer {
            isAdvancing = false
            passContext = nil
        }
        markerClaims.refresh(now: now, store: store) { world.idleReferencePlacements() }
        let actors = Dictionary(
            world.idleActors().map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first }
        )
        replaySavedPlays(actors: actors)
        releaseDeparted(actors: actors, now: now)
        letEndedClipsGo(actors: actors)
        endDepartedMeals(actors: actors)
        advanceSitStates(now: now)
        advanceKillMoveHolds(by: now - (lastHoldTime ?? now), actors: actors)
        lastHoldTime = now
        endFinishedPairs(now: now, actors: actors)
        approachMarks(now: now, actors: actors)
        claimMarkers(actors: actors, now: now)
        PackageIdles(owner: self).update(actors: actors)
        for key in sessions.keys.sorted() {
            guard let actor = actors[key] else { continue }
            step(actor, now: now)
        }
    }

    // MARK: - Markers

    /// An actor that left, died, or changed package lets go of its marker.
    private func releaseDeparted(actors: [ReferenceKey: IdleActorPresence], now: Float) {
        for (key, session) in sessions {
            let actor = actors[key]
            let keepsMarker = actor.map { !$0.isDead && IdleCore.usesMarkers($0.procedure) }
                ?? false
            let ending = session.playing.map { $0.end.isFinite && $0.end > now } ?? false
            let stillPlaying = ending && actor != nil
            guard
                session.marker != nil, !keepsMarker || !usesIdleMarkers,
                !stillPlaying else { continue }
            endIdle(of: key)
            sessions[key] = nil
        }
    }

    private func claimMarkers(actors: [ReferenceKey: IdleActorPresence], now: Float) {
        guard usesIdleMarkers, let world else { return }
        markerClaims.claim(actors: actors, sessions: &sessions, world: world, now: now)
    }

    var markers: [IdleMarkerPlacement] {
        markerClaims.markers
    }

    public func eventChanges(for actor: ReferenceKey) -> ResponseEventChanges {
        actor == .player ? responseChanges.player : responseChanges.actor
    }

    // MARK: - Playing

    private func step(_ actor: IdleActorPresence, now: Float) {
        guard !stopsEatingToMove(actor), var session = sessions[actor.key] else { return }
        let entryWaited = session.scripted != nil && entryIsPending(of: actor.key)
        if var playing = session.playing {
            playing.repeatLoops(until: now)
            let due = playing.events.prefix { $0.time <= now }
            playing.events.removeFirst(due.count)
            handToGraph(&playing, on: actor.key)
            session.playing = playing
            if !playing.throughGraph {
                applyObjectEvents(due.map(\.name), on: actor.key, endsWithIdle: true)
                due.forEach { world?.idleAnimationEvent($0.name, on: actor.key) }
            }
            if now >= playing.end, !playing.followUps.isEmpty {
                session.playing = nextSegment(after: playing, on: actor.key)
            } else if now >= playing.end {
                endIdle(of: actor.key, byItself: true)
                session.playing = nil
            } else if
                !playing.throughGraph,
                let playback = actorPlayback(actor.key),
                ObjectIdentifier(playback) != playing.playback
            {
                // From its own start, so the pose stays in step with the clip's root motion.
                playback.play(
                    playing.clip, startingAt: playing.start,
                    forSeconds: playing.end - playing.start
                )
                playing.playback = ObjectIdentifier(playback)
                session.playing = playing
            }
        }
        if
            let marker = session.marker, !session.arrived, !actor.isWalking,
            simd_distance(actor.feet, marker.position) <= markerSettings.arrivalRadius
        {
            session.arrived = true
            session.reselectAt = now
        }
        sessions[actor.key] = session
        if let waiting = session.waiting {
            retry(waiting, on: actor.key, now: now)
            return
        }
        if session.scripted != nil {
            sendScripted(on: actor, entryWaited: entryWaited)
            return
        }
        if session.marker == nil, session.packageList != nil, now >= session.reselectAt {
            PackageIdles(owner: self).select(for: actor, now: now)
            return
        }
        guard
            let marker = session.marker, session.arrived, now >= session.reselectAt,
            session.faced || faces(
                marker,
                actor: actor.key
            ) else { return }
        select(at: marker, for: actor.key, now: now)
    }
}

/// Picking and playing an idle.
extension IdleCoordinator {
    /// Runs the marker's selection for `actor` and plays the winner.
    @discardableResult
    func select(at marker: IdleMarkerPlacement, for actor: ReferenceKey, now: Float) -> IdleReport {
        Selection(owner: self).select(at: marker, for: actor, now: now)
    }

    /// Plays the chosen idle, or parks it in `waiting` while its plan or clip loads.
    /// The actor keeps its current clip until then.
    @discardableResult
    func play(
        _ selection: IdleSelection,
        on actor: ReferenceKey,
        source: String,
        timer: Float? = nil,
        now: Float
    ) -> IdleReport {
        let variant = sessions[actor]?.waiting?.variant ?? planVariant(for: actor)
        sessions[actor]?.waiting = nil
        guard let picked = selection.chosen, let plans else {
            return record(IdleReport(
                actor: actor, source: source, trace: selection.trace, chosen: nil, plan: nil,
                seconds: 0, failure: "no idle passed its conditions"
            ))
        }
        sessions[actor, default: Session()].savedPlay = SavedIdlePlay(idle: picked.id)
        let chosen = store?.withTreeFile(picked) ?? picked
        // An entry is sent once its clip is there, so only then can it be refused.
        let isEntry = source == Self.furnitureEntrySource
        if !isEntry, let refused = refusal(of: chosen, by: selection, source: source, on: actor) {
            return refused
        }
        let waiting = Waiting(selection: selection, source: source, timer: timer, variant: variant)
        let loaded = plans.plan(for: planKey(chosen, for: actor, variant: variant))
        guard let plan = loaded.plan else {
            guard let failure = loaded.failure else {
                return wait(waiting, on: actor, chosen: chosen, plan: nil)
            }
            return finish(IdleReport(
                actor: actor, source: source, trace: selection.trace,
                chosen: chosen.record.editorID, plan: nil, seconds: 0, failure: failure
            ), timer: timer, now: now)
        }
        let skeleton = skeletonPath(of: actor)
        if isLoading(plan, skeleton: skeleton, source: source, on: actor) {
            return wait(waiting, on: actor, chosen: chosen, plan: plan)
        }
        if let refused = refusal(of: chosen, by: selection, source: source, on: actor) {
            return refused
        }
        var failure: String?
        var seconds: Float = 0
        let holds = IdleCore.holds(plan, properties: chosen.record.properties)
        if !holds, waitsForGraph(source: source, on: actor) {
            return wait(waiting, on: actor, chosen: chosen, plan: plan)
        }
        if let skeleton, let chain = clips?.chain(of: plan, skeleton: skeleton, holds: holds) {
            seconds = chain.followUps.isEmpty
                ? (holds ? .infinity : IdleCore.playSeconds(
                    clipDuration: chain.first.duration,
                    properties: chosen.record.properties,
                    random: random
                ))
                : chain.first.duration
            start(chain, plan: plan, on: actor, at: (now, seconds))
            sessions[actor]?.playing?.source = source
            positions[actor] = plan.position
            if !chain.followUps.isEmpty {
                seconds = holds ? .infinity : chain.followUps.reduce(seconds) { $0 + $1.duration }
            }
        } else {
            failure = plan.clipPath == nil ? "no clip" : "the clip did not load"
        }
        return finish(IdleReport(
            actor: actor, source: source, trace: selection.trace,
            chosen: chosen.record.editorID, plan: plan, seconds: seconds, failure: failure
        ), timer: timer, now: now)
    }
}

/// Waiting for a load and recording the outcome of a play.
extension IdleCoordinator {
    private func retry(_ waiting: Waiting, on actor: ReferenceKey, now: Float) {
        let report = play(
            waiting.selection, on: actor, source: waiting.source, timer: waiting.timer, now: now
        )
        if report.failure != "loading" {
            entryArrived(report)
            exitArrived(report, now: now)
        }
    }

    private func wait(
        _ waiting: Waiting,
        on actor: ReferenceKey,
        chosen: ResolvedRecord<IdleAnimation>,
        plan: IdlePlaybackPlan?
    ) -> IdleReport {
        sessions[actor, default: Session()].waiting = waiting
        return record(IdleReport(
            actor: actor, source: waiting.source, trace: waiting.selection.trace,
            chosen: chosen.record.editorID, plan: plan, seconds: 0, failure: "loading"
        ))
    }

    /// The player has no playback, and a graph-driven NPC plays the idle through its
    /// graph; for both, the clip only times the idle.
    private func start(
        _ chain: Chain, plan: IdlePlaybackPlan,
        on actor: ReferenceKey, at time: (now: Float, seconds: Float)
    ) {
        let (now, planned) = time
        let segment = chain.first
        let clip = segment.clip
        leaveState(of: actor, now: now)
        let playback = actorPlayback(actor)
        // A rebuilt body has a new playback that the graph joins on its next update.
        let toGraph = playback == nil || playback?.isGraphDriven == true
            || world?.runsOwnGraph(actor) == true
        let raised = toGraph && plan.event.map {
            world?.raiseIdleEvent($0, state: plan.state, on: actor) ?? false
        } ?? false
        lastStartRaised = raised
        // A graph that took the event plays the clips and sends their annotations; the
        // idle only times them.
        let graphPlays = raised && playback != nil
        // Without a live graph, the trigger that would leave the state ends the idle, and
        // no clip of the state plays after it.
        let leave = graphPlays ? nil
            : plan.leaveTime(clipDuration: segment.duration, before: planned)
        let seconds = leave ?? planned
        let followUps = leave == nil ? chain.followUps : []
        if !graphPlays {
            playback?.play(clip, startingAt: now, forSeconds: seconds)
        }
        endObjects(of: actor)
        if !graphPlays, case let .attached(editorID, _, _) = plan.prop {
            // No graph sends the state's own payload events, so the idle does.
            let events = [
                AnimationObjectEvent.load(editorID: editorID).text,
                AnimationObjectEvent.draw(editorID: editorID).text
            ]
            applyObjectEvents(events, on: actor, endsWithIdle: true)
        }
        let held = !seconds.isFinite
        let duration = segment.duration
        let marks = segment.marks
        let lastExit = held || !followUps.isEmpty
        let events = IdleCore.playEvents(
            marks: marks,
            notify: lastExit ? BehaviorStateNotify(enter: plan.notify.enter) : plan.notify,
            clipDuration: duration, seconds: held ? duration : seconds
        ).map { IdleAnimationEvent(time: now + $0.time, name: $0.name) }
        sessions[actor, default: Session()].playing = Playing(
            clip: clip, start: now, end: now + seconds,
            exitEvents: plan.notify.exit, loopEnd: held && duration > 0 ? now + duration : nil,
            playback: playback.map(ObjectIdentifier.init), events: events, marks: marks,
            followUps: followUps, holdsLast: chain.holdsLast,
            throughGraph: graphPlays,
            rootMotion: plan.rootMotion, graphEvent: plan.event
        )
    }
}
