// Main-actor owner of the Papyrus VM in the engine loop: per-reference instance
// identity, one FIFO event queue, the fixed-step latent scheduler, and the save
// seam. Satellites: `PapyrusWorldEvents.swift`, `PapyrusWorldLifecycle.swift`,
// `PapyrusWorldPersistence.swift`. Persistent instances live until the session
// ends; a latent call on a retired instance faults when it wakes and is counted.

import DequeModule
import Foundation
import OpenSkyConditions
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsPEX
public import OpenSkyGameData
public import OpenSkyQuestsInterface
public import OpenSkyScriptingInterface

@MainActor
public final class PapyrusWorldRuntime {
    /// The headless script library and instance table this runtime drives.
    public let runtime: PapyrusRuntime
    /// Fixed-step scheduler for latent calls (`Utility.Wait` and friends).
    public let scheduler: PapyrusScheduler
    /// One fixed simulation step in seconds; `advance(delta:gameClock:)`
    /// accumulates wall time into whole steps of this size.
    public let fixedStepSeconds: Double
    /// Per-tick dispatch ceiling; tests lower it to force carry-over.
    public var budget: PapyrusTickBudget = .standard
    /// Instructions all scripts ran in the latest fixed step.
    public internal(set) var lastStepInstructions = 0
    /// Native calls the latest fixed step delayed to the next one.
    public internal(set) var lastStepDelayedCalls = 0
    /// Freezes the VM's own clock. While true, `advance(delta:gameClock:)` does
    /// nothing, and `stepFixed(gameClock:)` still steps one tick. Separate from
    /// `GameSession.worldSimPaused`, which pauses the whole simulation.
    public var isPaused = false

    /// The last script-variable snapshot and the generation it was built at.
    var cachedScriptVariables: (generation: Int, resolution: ScriptVariableResolution)?

    /// Stored state is internal rather than private because the lifecycle,
    /// event, and persistence satellites live in separate files.
    /// Written only through `storeInstance(_:for:)` and `retire(_:)`, which keep
    /// `instanceKeysByReference` in step.
    public internal(set) var instancesByKey: [PapyrusInstanceKey: PapyrusObjectHandle] = [:] {
        didSet {
            runtime.variableGeneration.advance()
            instanceRevision &+= 1
        }
    }

    /// Rises on every change of `instancesByKey`, so a per-frame scan can keep its list.
    public private(set) var instanceRevision: UInt64 = 0

    /// Each reference's live instance keys in key order, so an event on one reference
    /// does not filter every instance in the world.
    private(set) var instanceKeysByReference: [ReferenceKey: [PapyrusInstanceKey]] = [:]

    public var keysByHandle: [PapyrusObjectHandle: PapyrusInstanceKey] = [:]
    /// Instances whose `OnInit` has been delivered. Persists in the save
    /// chunk so a restore never refires it.
    public var firedOnInit: Set<PapyrusInstanceKey> = []
    /// Instances with an `OnInit` queued but not yet delivered, so a rebuild
    /// between enqueue and dispatch cannot enqueue a second one.
    public var pendingOnInit: Set<PapyrusInstanceKey> = []
    /// Which instances each attached cell owns, so detach retires the right
    /// ones.
    public var attachedByCell: [CellSceneLocation: Set<PapyrusInstanceKey>] = [:]
    /// The references of each cell that already sent `OnCellLoad`.
    public var cellLoadedReferences: [CellSceneLocation: Set<ReferenceKey>] = [:]
    /// Instances created from an `isPersistent` reference entry; these
    /// survive `detach`.
    public var persistentKeys: Set<PapyrusInstanceKey> = []
    /// Detached instances that wait for their `OnUnload` or `OnCellDetach` to run, then
    /// retire. A new attach of the cell keeps them.
    public var retiringKeys: Set<PapyrusInstanceKey> = []
    /// Which events each live instance's script chain defines, filled as they are asked.
    var handledEvents: [PapyrusInstanceKey: [String: Bool]] = [:]
    /// Instances belonging to a quest rather than a placed reference. Only
    /// `detachQuest(key:)` retires them. See `PapyrusWorldQuests.swift`.
    public var questInstanceKeys: Set<PapyrusInstanceKey> = []
    /// Script instances of one quest's filled aliases, keyed by the quest so
    /// `detachQuest(key:)` can retire them. The instances are keyed by the filled
    /// reference. See `PapyrusWorldQuests.swift`.
    public var questAliasInstanceKeys: [ReferenceKey: Set<PapyrusInstanceKey>] = [:] {
        didSet { aliasInstanceKeysCache = nil }
    }

    /// Every script cast reads the union of `questAliasInstanceKeys`, so it is kept.
    var aliasInstanceKeysCache: Set<PapyrusInstanceKey>?
    /// Filled quest aliases that VMAD binding resolves alias properties through. A
    /// value, so binding stays nonisolated. `.empty` without a quest layer.
    public var aliasResolution: QuestAliasResolution = .empty
    /// One handle per alias slot, filled or not, so an alias property is never None and
    /// `ForceRefTo` on an empty alias has a receiver. See `PapyrusWorldAliasSlots.swift`.
    var aliasSlotHandles: [PapyrusAliasSlot: PapyrusObjectHandle] = [:]
    public var aliasSlotsByHandle: [PapyrusObjectHandle: PapyrusAliasSlot] = [:]
    /// The alias slot each alias script instance serves.
    public var aliasSlotsByInstance: [PapyrusInstanceKey: PapyrusAliasSlot] = [:]
    /// Newest alias filled and bound, worded like a `recentEvents` entry, for
    /// the Scripts readout. Nil until a quest with an alias starts.
    var lastQuestAliasFill: String?
    /// Running magic effects with scripts, and the `ActiveMagicEffect` instances that
    /// serve them. See `PapyrusWorldEffectScripts.swift`.
    public var effectScripts = PapyrusEffectScripts()
    /// Script instances of dialogue responses, never retired; see `PapyrusWorldDialogue.swift`.
    public var dialogueInstanceKeys: Set<PapyrusInstanceKey> = []
    /// Dialogue result fragments enqueued this session, for the Scripts readout.
    public var dialogueFragmentsQueued = 0
    /// Scene begin, end, and phase fragments enqueued.
    public var sceneFragmentsQueued = 0
    /// The End scripts of spoken lines that may still run, with the function of each.
    var lineEndFragments: [PapyrusInstanceKey: String] = [:]
    /// The quest that owns each scene or topic whose fragment ran, for `GetOwningQuest`.
    public var fragmentQuests: [ReferenceKey: ReferenceKey] = [:]
    /// Stage fragments enqueued this session, for the Scripts readout.
    public var questFragmentsQueued = 0
    /// Newest fragment enqueued, worded like a `recentEvents` entry. Nil until
    /// a stage with a fragment is set.
    public var lastQuestFragment: String?
    /// `SetStage` and `Start` calls waiting for their quest's fragments to run.
    var latentQuestWaits: [PapyrusLatentQuestWait] = []
    /// The story event each `SendStoryEventAndWait` waits for, by its wait token.
    var storyWalkWaits: [UInt64: UInt64] = [:]
    /// The restored calls that ask for their event's walk at the next step.
    var restoredStoryWaits: [() -> Void] = []
    /// Asks the story manager for the walk of an event by its number.
    var awaitStoryEvent: ((UInt64, @escaping (Bool) -> Void) -> Void)?
    /// Saved calls a load could not restore yet, because a script of theirs still loads.
    var heldCallRestores = PapyrusHeldCallRestores()
    var heldEffectScripts = PapyrusHeldEffectScripts()
    /// High, so these tokens never meet the shell's own wait tokens.
    var nextLatentQuestToken: UInt64 = 1 << 62
    /// Quests a script started while they were stopping, in this step.
    var questRestarts: Set<ReferenceKey> = []
    /// Stopping quests a script asked to start, for the queue of the next step.
    var stoppingStartRequests: Set<ReferenceKey> = []
    /// Cells attached when a load replaced the session. Their next attach is a first one.
    var cellsToReattach: Set<CellSceneLocation> = []
    /// Alias scripts of a stopped quest. Its aliases are empty, so they hear no event of the
    /// reference they sat on, but other scripts still read them.
    var stoppedAliasKeys: Set<PapyrusInstanceKey> = []
    /// Handles of scripts a quest reset is making new; the next attach takes them again.
    var handlesToReuse: [PapyrusInstanceKey: PapyrusObjectHandle] = [:]
    /// The ticket of the next queued quest fragment.
    var nextFragmentTicket: UInt64 = 0
    /// Moves the queued quest starts one phase on, at the start of a step.
    var advanceQuestStarts: () -> Void = {}
    /// Moves starts and stops on while a menu pauses the queue.
    var advanceQuestPhases: () -> Void = {}
    /// Ends the starts whose start-up fragments have run, at the end of a step.
    var finishQuestStartUps: () -> Void = {}
    /// The single main-actor FIFO event queue; global order is preserved.
    public var eventQueue: [PapyrusScriptEvent] = []
    /// The next queue position a running drain reads. `retire` moves it back when it
    /// removes events the drain already passed, so the drain never reads past the end.
    var drainCursor: Int?
    /// Instances whose call used up its instruction slice. Their queued events stay
    /// queued, in order, until that call settles or waits on a latent call.
    var busyInstances: Set<PapyrusInstanceKey> {
        suspensionTracker.heldInstances
    }

    /// Update timers for `Form.RegisterForUpdate` and friends, advanced once per
    /// fixed step by `advanceUpdateTimers(gameClock:)`.
    public var updateTimers = PapyrusUpdateTimerRegistry()
    /// Who listens for each lowercased animation event, by the reference that sends it.
    public var animationEventListeners: [ReferenceKey: [String: Set<PapyrusInstanceKey>]] = [:]
    /// Each lowercased animation event as a script first spelled it.
    var animationEventSpellings: [String: String] = [:]
    /// The `RegisterForLOS` family, checked once a frame.
    public var lineOfSight = LineOfSightWatch()
    /// Instances that called `RegisterForTrackedStatsEvent`.
    public var trackedStatListeners: Set<PapyrusInstanceKey> = []
    /// Instances that called `RegisterForSleep`.
    public var sleepListeners: Set<PapyrusInstanceKey> = []
    /// Master-list resolver from the latest attach, so an event argument naming a
    /// base record (`OnHit`'s `akSource`) becomes world identity. Nil until the
    /// first attach. One resolver per session.
    public private(set) var formIDResolver: FormIDResolver?
    /// Attach, dispatch, and restore skips, for inspection and acceptance.
    public var skips = PapyrusWorldSkipTally()
    /// VMAD property-binding skips aggregated across every attach.
    var bindingSkips = ScriptBindingTally()

    /// Resolves a script name to its compiled form on first need. Nil means no
    /// library (headless tests). Failed names go into `unresolvableScripts`, so they
    /// are not decoded again.
    public var scriptProvider: ((String) -> PexFile?)?
    /// The off-main script source used during play: a script and its ancestors, or
    /// `.loading`. Wins over `scriptProvider` when set.
    public var scriptLibrary: ((String) -> AssetLoadState<[PexFile]>)?
    /// Script names the provider already failed to resolve, keyed lowercased.
    var unresolvableScripts: Set<String> = []
    /// `PexObject.staticCallScripts` of each loaded script, keyed lowercased.
    var staticCallScriptsByKey: [String: [String]] = [:]
    /// Attaches and fragments that wait for a script to load, oldest first.
    public var deferredScriptWork: [PapyrusDeferredScriptWork] = []

    /// Handles for references with no script instance, such as the player. Allocated
    /// down from `UInt64.max`, while instance handles count up from 1.
    public var opaqueHandlesByKey: [ReferenceKey: PapyrusObjectHandle] = [:]
    public var opaqueKeysByHandle: [PapyrusObjectHandle: ReferenceKey] = [:]
    var nextOpaqueHandleValue = UInt64.max
    /// Attaches the scripts of a stopped quest or an unloaded reference; true when
    /// any attached.
    var attachOnUse: ((ReferenceKey) -> Bool)?
    /// The scripts a stopped quest or an unloaded reference would attach; empty otherwise.
    var scriptsOfTarget: ((ReferenceKey) -> [String])?
    /// Activation depth of the event currently being dispatched; 0 while
    /// nothing is dispatching, which is the depth a player use-key activation
    /// starts from. Read by `queueOnActivate(target:activator:)`.
    private(set) var currentActivationDepth = 0
    /// How many cell attaches this session has seen.
    var attachCount: UInt64 = 0

    /// What the most recent tick that actually stepped did, so an inspector
    /// can read the per-frame budget spend the callers otherwise discard.
    /// Deliberately not overwritten by a zero-step `advance`: a paused or
    /// sub-step frame would otherwise wipe the only sample there is.
    public private(set) var lastTickReport: PapyrusTickReport = .zero

    /// Preformatted names of the most recently dispatched events, oldest
    /// first, at most `recentEventLimit` of them. `eventQueue` holds what is
    /// still pending, so this is the only record of what already ran.
    var recentEvents: [String] {
        Array(recentEventRing)
    }

    private var recentEventRing: Deque<String> = []
    /// Recent-event entries pushed out of the ring by newer ones.
    private(set) var droppedRecentEventCount = 0

    public let suspensionTracker: PapyrusWorldSuspensionTracker
    public var accumulatorSeconds = 0.0
    /// Menu time not yet spent on a whole menu step.
    public var menuAccumulatorSeconds = 0.0

    /// Cap on whole steps one `advance` may run, so a long hitch cannot
    /// snowball into a burst of catch-up simulation.
    public static let maximumStepsPerAdvance = 4

    /// How deep a chain of script activations may go before `OnActivate` is refused.
    /// Player use starts at depth 0. Refusals count as
    /// `activationRecursionCappedTotal`.
    static let maximumActivationDepth = 8

    /// Entries `recentEvents` retains, matching
    /// `RuntimeStateSnapshot.journalTailLimit`: both feed a state read
    /// that shows recent history rather than a whole session.
    static let recentEventLimit = 8

    /// Marks the depth every activation queued from inside this dispatch sits
    /// at. A latent handler that resumes on a later tick has lost the depth
    /// and re-enters at 0; that is a stated simplification, and the per-tick
    /// event budget still bounds the damage.
    func withActivationDepth<Result>(
        _ depth: Int, _ body: () -> Result
    ) -> Result {
        let previous = currentActivationDepth
        currentActivationDepth = depth
        defer { currentActivationDepth = previous }
        return body()
    }

    public init(runtime: PapyrusRuntime, fixedStepSeconds: Double = 1.0 / 30.0) {
        self.runtime = runtime
        let step = fixedStepSeconds > 0 ? fixedStepSeconds : 1.0 / 30.0
        self.fixedStepSeconds = step
        scheduler = PapyrusScheduler(runtime: runtime, fixedStepSeconds: step)
        let tracker = PapyrusWorldSuspensionTracker()
        suspensionTracker = tracker
        scheduler.onResume = { call, outcome in
            tracker.noteResume(of: call, outcome: outcome)
        }
        runtime.isSameObject = { [weak self] in
            self?.activationRuns.isSameObject($0, $1) ?? false
        }
        runtime.siblingInstance = { [weak self] in self?.activationRuns.sibling(of: $0, as: $1) }
        runtime.aliasSlotInstance = { [weak self] handle, typeName in
            guard let self, let slot = aliasSlotsByHandle[handle] else { return nil }
            return questRuns.aliasInstance(of: slot, as: typeName)
        }
        runtime.describeHandle = { [weak self] in self?.referenceKey(for: $0)?.description }
        runtime.loadScript = { [weak self] in self?.resolveScript(named: $0) ?? false }
    }

    /// Keeps the attach's master-list resolver for later event arguments.
    /// Lives here rather than in the lifecycle satellite because the setter is
    /// private to this file.
    public func retainFormIDResolver(_ resolver: FormIDResolver) {
        formIDResolver = resolver
    }

    /// Keeps `report` as the latest tick sample. Lives here rather than in the
    /// event satellite because the setter is private to this file.
    public func retainTickReport(_ report: PapyrusTickReport) {
        lastTickReport = report
    }

    /// Appends `event` to the recent-event ring, evicting the oldest entry
    /// and counting it once the ring is full.
    func recordDispatchedEvent(_ event: PapyrusScriptEvent) {
        recentEventRing.append(
            "\(event.functionName) -> \(event.target.scriptName)"
        )
        while recentEventRing.count > Self.recentEventLimit {
            recentEventRing.removeFirst()
            droppedRecentEventCount += 1
        }
    }

    /// Appends one event to the FIFO queue; delivery happens on a later tick.
    public func enqueue(_ event: PapyrusScriptEvent) {
        guard !questRuns.isDeaf(to: event) else { return }
        var event = event
        if
            questInstanceKeys.contains(event.target),
            event.functionName.lowercased().hasPrefix("fragment_")
        {
            event.fragment = PapyrusFragmentMark(
                ticket: nextFragmentTicket, holdsPhase: event.fragment?.holdsPhase ?? false
            )
            nextFragmentTicket &+= 1
        }
        eventQueue.append(event)
    }

    /// Enqueues `OnInit` unless it already fired or is already queued.
    /// `OnInit` fires once ever per instance and the fired set persists.
    func enqueueOnInitIfNeeded(_ key: PapyrusInstanceKey) {
        guard !firedOnInit.contains(key), !pendingOnInit.contains(key) else {
            return
        }
        pendingOnInit.insert(key)
        eventQueue.append(PapyrusScriptEvent(
            target: key, functionName: PapyrusEngineEvents.onInit, arguments: []
        ))
    }

    /// True once `name` is in the script library, loading it on first need. A miss
    /// is remembered. Ancestors load too, so an inherited call such as
    /// `Quest.SetStage` dispatches under the declaring script's name.
    public func resolveScript(named name: String) -> Bool {
        scriptAvailability(named: name) == .ready
    }

    /// Like `resolveScript(named:)`, but tells a script that still loads from a missing one.
    public func scriptAvailability(named name: String) -> PapyrusScriptAvailability {
        let own = scriptFileAvailability(named: name)
        guard own == .ready else { return own }
        var parent = runtime.script(named: name)?.parentClassName ?? ""
        var visited: Set<String> = [PapyrusRuntime.key(name)]
        while !parent.isEmpty, visited.insert(PapyrusRuntime.key(parent)).inserted {
            switch scriptFileAvailability(named: parent) {
            case .ready: parent = runtime.script(named: parent)?.parentClassName ?? ""
            case .loading: return .loading
            case .missing: return .ready
            }
        }
        return .ready
    }

    /// One script file into the library, with no chain walk. A miss is remembered
    /// so the next attach naming it costs a set lookup.
    private func scriptFileAvailability(named name: String) -> PapyrusScriptAvailability {
        if runtime.script(named: name) != nil {
            return .ready
        }
        let key = PapyrusRuntime.key(name)
        guard !unresolvableScripts.contains(key) else { return .missing }
        let files: [PexFile]
        if let scriptLibrary {
            switch scriptLibrary(name) {
            case .loading: return .loading
            case .failed:
                unresolvableScripts.insert(key)
                return .missing
            case let .ready(chain): files = chain
            }
        } else if let scriptProvider {
            guard let file = scriptProvider(name) else {
                unresolvableScripts.insert(key)
                return .missing
            }
            files = [file]
        } else {
            return .missing
        }
        for file in files
            where !file.objects.contains(where: { runtime.script(named: $0.name) != nil })
        {
            runtime.register(file)
        }
        // A file whose objects do not include the requested name is as useless
        // as a missing one; do not ask for it again.
        guard runtime.script(named: name) != nil else {
            unresolvableScripts.insert(key)
            return .missing
        }
        return .ready
    }

    /// One reference's instances in key order.
    func instanceKeys(on reference: ReferenceKey) -> [PapyrusInstanceKey] {
        instanceKeysByReference[reference] ?? []
    }

    /// Records a live instance under `key`, replacing the handle the key held.
    public func storeInstance(_ handle: PapyrusObjectHandle, for key: PapyrusInstanceKey) {
        if instancesByKey.updateValue(handle, forKey: key) == nil {
            var keys = instanceKeysByReference[key.reference] ?? []
            keys.insert(key, at: keys.firstIndex { key < $0 } ?? keys.endIndex)
            instanceKeysByReference[key.reference] = keys
        }
        keysByHandle[handle] = key
    }

    /// Drops the instance under `key` from both tables and returns its handle.
    func removeInstance(for key: PapyrusInstanceKey) -> PapyrusObjectHandle? {
        guard let handle = instancesByKey.removeValue(forKey: key) else { return nil }
        instanceKeysByReference[key.reference]?.removeAll { $0 == key }
        if instanceKeysByReference[key.reference]?.isEmpty == true {
            instanceKeysByReference.removeValue(forKey: key.reference)
        }
        keysByHandle.removeValue(forKey: handle)
        return handle
    }
}

/// Nonisolated bookkeeping shared between `PapyrusScheduler.onResume` (a
/// nonisolated closure) and the main-actor world runtime. Both touch it only
/// from the main actor; the class exists because a main-actor closure cannot
/// be stored on the nonisolated scheduler.
nonisolated public final class PapyrusWorldSuspensionTracker {
    public struct StepSummary: Sendable {
        public let resumed: Int
        public let faulted: Int
    }

    private var instanceByID: [UInt64: PapyrusInstanceKey] = [:]
    private var holdingIDs: Set<UInt64> = []
    private var markByID: [UInt64: PapyrusFragmentMark] = [:]
    private var resumed = 0
    private var faulted = 0

    /// Instances with a suspended call that holds them.
    var heldInstances: Set<PapyrusInstanceKey> {
        Set(holdingIDs.compactMap { instanceByID[$0] })
    }

    /// Instances with any suspended call, such as a `Utility.Wait`.
    var suspendedInstances: Set<PapyrusInstanceKey> {
        Set(instanceByID.values)
    }

    /// The mark and instance of each quest fragment that waits in a latent call.
    var fragments: [(mark: PapyrusFragmentMark, instance: PapyrusInstanceKey)] {
        markByID.compactMap { id, mark in instanceByID[id].map { (mark, $0) } }
    }

    /// The fragment whose call `id` waits.
    func fragment(waiting id: UInt64) -> PapyrusFragmentMark? {
        markByID[id]
    }

    /// The instance whose call `id` waits, or nil for an untracked call.
    public func instance(waiting id: UInt64) -> PapyrusInstanceKey? {
        instanceByID[id]
    }

    /// Tracks the suspension `call` of `instance`.
    public func begin(
        _ call: SuspendedCall, instance: PapyrusInstanceKey, fragment: PapyrusFragmentMark? = nil
    ) {
        instanceByID[call.id] = instance
        markByID[call.id] = fragment
        if call.holdsInstance {
            holdingIDs.insert(call.id)
        }
    }

    /// Drops every suspension owned by a retired instance and returns their ids.
    @discardableResult
    public func forget(instance key: PapyrusInstanceKey) -> Set<UInt64> {
        let ids = Set(instanceByID.filter { $0.value == key }.keys)
        instanceByID = instanceByID.filter { $0.value != key }
        holdingIDs.subtract(ids)
        markByID = markByID.filter { !ids.contains($0.key) }
        return ids
    }

    /// Forgets every suspension, as a load does.
    func reset() {
        instanceByID.removeAll()
        holdingIDs.removeAll()
        markByID.removeAll()
    }

    /// Follows one woken call: a re-suspension is tracked under its new id, a
    /// terminal outcome settles the call.
    public func noteResume(of call: SuspendedCall, outcome: PapyrusRunOutcome) {
        resumed += 1
        let key = instanceByID.removeValue(forKey: call.id)
        holdingIDs.remove(call.id)
        let mark = markByID.removeValue(forKey: call.id)
        switch outcome {
        case let .suspended(next):
            if let key {
                begin(next, instance: key, fragment: mark)
            }
        case .completed:
            break
        case .faulted:
            faulted += 1
        }
    }

    /// Returns and resets the per-step counters.
    public func drainStep() -> StepSummary {
        defer {
            resumed = 0
            faulted = 0
        }
        return StepSummary(resumed: resumed, faulted: faulted)
    }
}

extension PapyrusWorldRuntime {
    public var lifecycle: Lifecycle {
        Lifecycle(world: self)
    }

    var scriptEvents: ScriptEvents {
        ScriptEvents(world: self)
    }

    var questRuns: QuestScriptRuns {
        QuestScriptRuns(world: self)
    }

    var fragmentRuns: FragmentRuns {
        FragmentRuns(world: self)
    }

    var activeEffects: ActiveEffects {
        ActiveEffects(world: self)
    }

    var timers: Timers {
        Timers(world: self)
    }

    var activationRuns: ActivationRuns {
        ActivationRuns(world: self)
    }

    var readouts: Readouts {
        Readouts(world: self)
    }

    /// Attaching scripts to references as cells load, retiring them, and reset.
    public struct Lifecycle {
        let world: PapyrusWorldRuntime
    }

    /// The engine events scripts listen for, queued and drained.
    struct ScriptEvents {
        let world: PapyrusWorldRuntime
    }

    /// Quest and alias scripts, and latent quest calls.
    struct QuestScriptRuns {
        let world: PapyrusWorldRuntime
    }

    /// Topic, scene, package, and perk fragments.
    struct FragmentRuns {
        let world: PapyrusWorldRuntime
    }

    /// Magic effect scripts on actors.
    struct ActiveEffects {
        let world: PapyrusWorldRuntime
    }

    /// Update timers, menu time, and the calls that wait.
    struct Timers {
        let world: PapyrusWorldRuntime
    }

    /// OnActivate events and the activation depth.
    struct ActivationRuns {
        let world: PapyrusWorldRuntime
    }

    /// What the runtime reports about its scripts.
    struct Readouts {
        let world: PapyrusWorldRuntime
    }
}
