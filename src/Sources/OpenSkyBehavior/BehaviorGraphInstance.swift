// One running behavior graph: the decoded graph's variables, events, and
// per-node runtime state. Two instances over one decoded file share only the
// immutable decode. The generator, clip, and modifier semantics live in the
// satellite files; this file owns the state and the update order.

import Foundation
public import OpenSkyFormatsAnimation
import simd

/// Where a decoded object comes from. The engine answers from a parsed
/// packfile through `HKBClassRegistry`; a test answers from a dictionary of
/// structs it built in code, with no bytes anywhere.
nonisolated public protocol BehaviorObjectSource {
    func object(at target: HKXPointerTarget) -> (any HKBClass)?
    func className(at target: HKXPointerTarget) -> String?
    /// Caches every graph over the same file may share; nil when graphs share nothing.
    var fileCaches: BehaviorFileCaches? { get }
}

nonisolated extension BehaviorObjectSource {
    public var fileCaches: BehaviorFileCaches? {
        nil
    }
}

/// What graphs over one behavior file can build once for all of them. Not `Sendable`:
/// its owner keeps it on one actor, as `SharedBehaviorObjectSource` does.
nonisolated public final class BehaviorFileCaches {
    /// The global wildcards below a root, listed by the first graph that needs them.
    var globalWildcards: [BehaviorGlobalWildcardKey: BehaviorGlobalWildcardList] = [:]
    /// The lowercased event names of every file this one references, found once.
    var referencedEventNames: Set<String>?

    public init() {}
}

/// The packfile-backed source: decode on demand through the class registry.
nonisolated public struct HKXBehaviorObjectSource: BehaviorObjectSource, Sendable {
    public let graph: HKXObjectGraph

    public func object(at target: HKXPointerTarget) -> (any HKBClass)? {
        HKBClassRegistry.decode(at: target, in: graph)
    }

    public func className(at target: HKXPointerTarget) -> String? {
        graph.className(at: target)
    }
}

/// The runtime state of one node, keyed by where the node lives in the
/// packfile. A behavior graph is a DAG — a bone weight array or a transition
/// effect is shared by many parents — so state is per object, exactly as Havok
/// keys it, rather than per path through the tree.
nonisolated public struct BehaviorNodeState: Equatable, Sendable {
    /// True between the update that first reached this node and the update
    /// that stopped reaching it.
    public var isActivated = false
    /// Seconds into the clip window, for a clip generator.
    var localTime: Float = 0
    /// `localTime` before the update in progress advanced it.
    var previousLocalTime: Float = 0
    /// A ping-pong clip runs from its end toward its start.
    var playsBack = false
    /// How many times the clip has wrapped since activation, so an acyclic
    /// trigger can fire on the first cycle only.
    var cycleCount = 0
    /// Seconds since activation, for a timer modifier.
    var elapsed: Float = 0
    /// True once a timer modifier has raised its alarm.
    var hasFiredAlarm = false
    /// Events counted, for the every-N-events modifier.
    var eventCount = 0
    /// Whether an event-driven modifier is currently running its wrapped one.
    var isModifierRunning = false
    /// True once the node ran its one-time setup; `isActivated` only marks it reachable.
    var hasSeeded = false
    /// True while a clip waits on its start pose; its time-0 events fire once it runs.
    var isHeldAtStart = false
    /// `localTime` as a fraction of the clip window, which clip synchronization reads and
    /// writes; stored because the window length lives in the generator.
    var phase: Float = 0
    /// PID error terms, for a damping modifier. A scalar uses `x`.
    var errorSum = SIMD4<Float>()
    var previousError = SIMD4<Float>()
    /// Last seen truth per slot, for edge detectors and expression event modes.
    var flags: [Bool] = []
    /// Per slot: true once the slot has sent its event since activation.
    var sentFlags: [Bool] = []
    /// Per-bone or per-axis blend weights, for the aiming and IK modifiers.
    var weights: [Float] = []
    /// The band an events-from-range modifier was in last update.
    var rangeIndex: Int?
    /// Events to count before the next send, for the every-N-events modifier.
    var eventThreshold = 0
    /// The pose a cyclic blend crossfades away from, while it does.
    var crossBlendSource: BehaviorPose?
    /// The blend parameter a cyclic blend transition holds while frozen.
    var frozenBlendParameter: Float?
    /// The offset clip pose a `BSOffsetAnimationGenerator` holds, and where it was taken.
    var offsetLayer: BehaviorPose?
    var offsetFrame: Int?
    var offsetFraction: Float = 0
    /// What an `hkbPoseMatchingGenerator` keeps between updates.
    var poseMatch: BehaviorPoseMatchState?
}

/// What one update produced: the pose, the root travel kept beside it, and the
/// events the update saw. This is the contract items 14.4 through 14.6 consume.
nonisolated public struct BehaviorUpdateResult: Equatable, Sendable {
    /// Local TRS per skeleton bone. The root bone is left at its reference
    /// pose; its animated travel is in `rootMotion`. Only a paired clip that does not move
    /// its actor draws its root track here.
    public let bones: [HKABonePose]
    public let rootMotion: BehaviorRootMotion
    /// Events visible during this update, in the order they were raised.
    public let firedEvents: [BehaviorEvent]
    /// Clip annotations and child graph events this graph declares no event for. The
    /// engine still acts on them, such as `SoundPlay.<editor ID>` in any clip.
    public let unboundEvents: [String]
    /// Clip annotations this graph and its referenced graphs matched no event of their own
    /// for. The root warns about one the project's table knows (`ActorGraphDroppedEvents`).
    public var unmatchedAnnotations: [BehaviorUnmatchedEvent]
}

/// A clip annotation its clip's own graph declares no event for.
nonisolated public struct BehaviorUnmatchedEvent: Equatable, Sendable {
    public let clipGenerator: String
    public let name: String
    /// The `hkbBehaviorGraph` name of the clip's own graph; empty when it has none.
    public let graph: String

    public init(clipGenerator: String, name: String, graph: String) {
        self.clipGenerator = clipGenerator
        self.name = name
        self.graph = graph
    }
}

/// One graph instance: decoded objects in, poses and events out.
nonisolated public final class BehaviorGraphInstance {
    /// How deep the generator walk may go before it stops and tallies. Vanilla
    /// player graphs nest well under this; a cycle would otherwise recurse
    /// without end, and a decoded graph is untrusted external input.
    public static let maximumDepth = 64

    public let skeleton: BehaviorSkeleton

    let source: any BehaviorObjectSource
    /// Caches every actor over the same file can use.
    var fileCaches: BehaviorFileCaches? {
        source.fileCaches
    }

    private let clips: any BehaviorClipSource
    public let root: HKXPointerTarget?

    /// Where `hkbBehaviorReferenceGenerator` names resolve. Nil leaves every
    /// reference unresolved and tallied.
    public var references: (any ReferenceSource)?
    /// Child instances by reference key, built on first reach. The optional is
    /// stored so a name that will not resolve is looked up once.
    var referencedGraphs: [String: BehaviorGraphInstance?] = [:]
    var referencedEventNames: Set<String>?
    /// What each referenced graph produced during the update in progress, so a
    /// reference reached twice advances its child's clock once.
    public var referencedResults: [String: BehaviorUpdateResult] = [:]
    /// What each generator produced during the update in progress, nil outside one. A
    /// node that several parents share, as the carry-arm layers share the locomotion
    /// machine, advances its clips and fires its events once per update.
    var generatedThisUpdate: [HKXPointerTarget: BehaviorPose]?
    /// Event names pulled up out of each referenced graph on the last update
    /// that reached it, so pushing the parent's active set back down does not
    /// hand a child its own event a second time (see
    /// BehaviorReferenceResolution.swift).
    public var pulledEventNames: [String: Set<String>] = [:]
    /// Reference keys of this instance and everything above it, so a modded
    /// graph that references its own ancestor is refused by name rather than
    /// recursed into.
    var referenceAncestry: Set<String> = []

    /// The clip source, shared with any graph this one references.
    public var clipSource: any BehaviorClipSource {
        clips
    }

    public private(set) var variables: BehaviorVariableStore
    /// The event queue and the tally are internal rather than `private(set)`
    /// because the evaluation satellites beside this file mutate both, and an
    /// extension in another file cannot reach a private setter.
    public var events: BehaviorEventQueue
    public var tally: BehaviorTally
    /// What the state machines remember between updates.
    var machineMemory = MachineMemory()
    /// The ragdoll and character hand-offs between the graph and physics.
    public var physics = PhysicsOutputs()
    /// The actor's placement and foot IK switch, which the bone modifiers read.
    public var characterContext: BehaviorCharacterContext {
        get { physics.characterContext }
        set { physics.characterContext = newValue }
    }

    /// What the other node families remember between updates.
    var nodeMemory = NodeMemory()
    public private(set) var isActive = false
    public private(set) var time: Float = 0

    /// Per-node runtime state, and which nodes the update in progress reached.
    public var nodeStates: [HKXPointerTarget: BehaviorNodeState] = [:]
    public var reachedThisUpdate: Set<HKXPointerTarget> = []

    /// Update index at which each event id was last active, so a transition's
    /// trigger and initiate intervals can be read as event windows.
    public var eventLastSeen: [Int: Int] = [:]
    /// The playback phase a sync master or a synchronizing transition is
    /// imposing on the clips below the node being evaluated. `seedOnly` marks
    /// a transition's one-shot alignment apart from a blender's continuous one.
    public var pendingClipPhase: (value: Float, seedOnly: Bool)?
    /// A synced blender's leader place between shared sync points, for its followers.
    public var pendingSyncAnchor: BehaviorSyncAnchor?
    /// The start states a transition hands to the machines below it, outermost
    /// first. Each machine that enters below it takes the first one.
    public var pendingNestedStateIds: [Int] = []

    /// Variable indexes a node wrote back this update, so a deactivating node
    /// does not overwrite what a newly active one just wrote.
    public var variablesWrittenThisUpdate: Set<Int> = []

    /// What every state machine the last update reached is doing, in walk
    /// order. This is the state path items 14.5 and 14.6 read, and what the
    /// real-data test asserts against the census state names.
    public private(set) var activeStates: [BehaviorActiveState] = []
    /// The list being built by the update in progress.
    public var activeStatesThisUpdate: [BehaviorActiveState] = []
    /// The `iState` the last update's state tagging generators published, or nil.
    public private(set) var stateTag: BehaviorStateTag?
    /// The tag being chosen by the update in progress.
    public var stateTagThisUpdate: BehaviorStateTag?
    /// The NIF sequences the last update's `BGSGamebryoSequenceGenerator` nodes play, in
    /// walk order: the graph's own mesh plays them, not the skeleton.
    public private(set) var gamebryoSequences: [String] = []
    var gamebryoSequencesThisUpdate: [String] = []
    /// Times the played sequences and raises their text keys; nil raises none.
    public var sequenceClock: GamebryoSequenceClock?
    /// How the last update's synchronized clip brings its actor to the mark, or nil.
    public private(set) var synchronizedMark: BehaviorSynchronizedMark?
    var synchronizedMarkThisUpdate: BehaviorSynchronizedMark?
    /// Set by the world until every actor of a pair is in place: synchronized clips keep
    /// their first pose (docs/skyrim/animation/paired-animations.md#reaching-the-mark).
    public var holdsSynchronizedClips = false

    /// What the update in progress raised that this graph declares no event for.
    public var unboundEvents: [String] = []
    public var unmatchedAnnotations: [BehaviorUnmatchedEvent] = []
    /// The decoded graph's `m_name`, for the dropped-event warning.
    public var graphName: String?
    /// True when the update in progress reached a clip that is still loading.
    public var isWaitingForClip = false
    /// The bones of the last update that had every clip it reached, held while
    /// a clip loads so the character keeps its pose instead of snapping to rest.
    /// Until the first such update, a waiting update returns no bones.
    private(set) var lastCompleteBones: [HKABonePose]?

    /// The project's speed tables, which the graph's speed samplers look up.
    public var speedSamples: SpeedSampleProject?

    /// What a character-property binding reads, and the graph's own property names.
    public var characterProperties = BehaviorCharacterProperties.empty {
        didSet {
            mirror = characterProperties.mirror.map { BehaviorMirror($0, skeleton: skeleton) }
        }
    }

    /// The character's mirror, built when its properties arrive.
    private(set) var mirror: BehaviorMirror?
    public let characterPropertyNames: [String?]

    /// Compiled nodes, cached so a DAG node shared by ten parents decodes
    /// once. The optional is stored so a miss is remembered as a miss.
    private var compiled: [HKXPointerTarget: BehaviorCompiledNode?] = [:]

    public init(
        root: HKXPointerTarget?,
        data: HKBBehaviorGraphData?,
        source: any BehaviorObjectSource,
        skeleton: BehaviorSkeleton,
        clips: any BehaviorClipSource = EmptyBehaviorClipSource(),
        tallyNameLimit: Int = BehaviorTally.defaultNameLimit
    ) {
        self.root = root
        self.source = source
        self.skeleton = skeleton
        self.clips = clips
        variables = BehaviorVariableStore(data: data)
        characterPropertyNames = data?.stringData?.characterPropertyNames ?? []
        events = BehaviorEventQueue(data: data)
        tally = BehaviorTally(nameLimit: tallyNameLimit)
    }

    /// Builds an instance over a decoded `hkbBehaviorGraph` in a parsed
    /// packfile — the engine-side entry point. Instances over one file share `objects`.
    public convenience init(
        graph: HKBBehaviorGraph,
        in objectGraph: HKXObjectGraph,
        skeleton: BehaviorSkeleton,
        clips: any BehaviorClipSource = EmptyBehaviorClipSource(),
        objects: SharedBehaviorObjectSource? = nil,
        tallyNameLimit: Int = BehaviorTally.defaultNameLimit
    ) {
        self.init(
            root: graph.rootGenerator,
            data: graph.data,
            source: objects ?? HKXBehaviorObjectSource(graph: objectGraph),
            skeleton: skeleton,
            clips: clips,
            tallyNameLimit: tallyNameLimit
        )
        graphName = graph.name
    }

    // MARK: - Lifecycle

    /// Starts the graph. Idempotent; a second call on a running instance does
    /// nothing, because Havok's activation is a state and not an edge.
    public func activate() {
        guard !isActive else { return }
        isActive = true
        time = 0
    }

    /// Stops the graph, deactivating every node that was running. Nodes are
    /// deactivated in packfile order so the events their deactivation raises
    /// come out in the same order on every run.
    public func deactivate() {
        guard isActive else { return }
        deactivateNodes(Set(nodeStates.keys))
        nodeStates = [:]
        activeStates = []
        stateTag = nil
        nodeMemory.stateTags.forgetStarts()
        gamebryoSequences = []
        pulledEventNames = [:]
        isActive = false
    }

    /// Starts the graph again from every machine's start state. The events that leaving
    /// the old states raised are dropped, and the variables stay, as `deactivate()` keeps them.
    public func restart() {
        deactivate()
        events.discardAll()
        activate()
    }

    /// Advances the graph by one fixed timestep and returns the pose, root travel,
    /// and events. Order: queued events become active; the tree is walked depth
    /// first, bindings applied just before each node; nodes not reached are
    /// deactivated; the event set is returned.
    @discardableResult
    public func update(deltaTime: Float) -> BehaviorUpdateResult {
        UpdateStep(owner: self).update(deltaTime: deltaTime)
    }

    // MARK: - Object access

    /// The decoded object at `target`, cached. A location with no registered
    /// class, or a class with no decoder, comes back nil and is tallied once.
    public func object(at target: HKXPointerTarget) -> (any HKBClass)? {
        compiledNode(at: target)?.object
    }

    /// The node at `target` with its children and bindings resolved, built once.
    public func compiledNode(at target: HKXPointerTarget) -> BehaviorCompiledNode? {
        UpdateStep(owner: self).compiledNode(at: target)
    }

    /// The clip a generator names, or nil: a wait while it loads, else one tally entry.
    func clip(named name: String?, bindingIndex: Int) -> (any BehaviorClip)? {
        guard let found = clips.clip(named: name, bindingIndex: bindingIndex) else {
            if clips.isLoading(named: name, bindingIndex: bindingIndex) {
                isWaitingForClip = true
            } else {
                tally.noteUnresolvedClip(name)
            }
            return nil
        }
        return clipPlayback.pairedView(of: found, named: name)
    }

    /// Marks `target` as reached this update, activating it on the first reach.
    /// Returns its state, which callers mutate through `nodeStates`.
    @discardableResult
    public func markReached(_ target: HKXPointerTarget) -> BehaviorNodeState {
        reachedThisUpdate.insert(target)
        if let existing = nodeStates[target], existing.isActivated {
            return existing
        }
        var state = BehaviorNodeState()
        state.isActivated = true
        nodeStates[target] = state
        return state
    }

    // MARK: - Bindings

    /// The variable values bound onto `object` right now, keyed by the member
    /// path the binding names. Recomputed per evaluation rather than cached,
    /// because a binding must see a variable another node wrote this update.
    public func boundValues(of node: BehaviorCompiledNode) -> [String: BehaviorVariableValue] {
        guard let compiled = node.bindings else { return [:] }
        var values: [String: BehaviorVariableValue] = [:]
        // `isDisabled` already reads the enable binding.
        for index in compiled.bindings.indices where index != compiled.enableIndex {
            let binding = compiled.bindings[index]
            // A bone weight array is an object; the blender child reads it itself.
            if binding.bindingType == 1, characterProperty(binding).map(
                characterProperties.holdsObject(named:)
            ) == true {
                continue
            }
            guard let value = resolve(binding) else { continue }
            guard let path = compiled.paths[index], let memberPath = binding.memberPath else {
                // An empty path binds the object wholesale, which only Havok's
                // pointer variables can do; nothing in this evaluator can act
                // on one, so it is recorded rather than guessed at.
                tally.noteUnappliedBinding(binding.memberPath)
                continue
            }
            tally.noteBinding(memberPath)
            values[path] = value
        }
        return values
    }

    /// The current value of one binding, or nil with a tally entry when it
    /// cannot be applied.
    func resolve(_ binding: HKBVariableBinding) -> BehaviorVariableValue? {
        let value = binding.bindingType == 1
            ? characterProperty(binding).flatMap(characterProperties.value(named:))
            : binding.bindingType == 0 ? variables.value(at: binding.variableIndex) : nil
        guard let value else {
            tally.noteUnappliedBinding(binding.memberPath)
            return nil
        }
        guard binding.bitIndex >= 0 else { return value }
        // A bit-addressed binding reads one bit of a packed word variable.
        let bit = binding.bitIndex
        guard bit < 32 else {
            tally.noteUnappliedBinding(binding.memberPath)
            return nil
        }
        return .bool(value.intValue & (1 << bit) != 0)
    }
}

nonisolated extension BehaviorGraphInstance {
    // MARK: - External input

    /// Sets a graph variable by name. False when the graph declares no such variable, so a
    /// caller learns an input has no home instead of losing it silently.
    @discardableResult
    public func setVariable(_ value: BehaviorVariableValue, named name: String) -> Bool {
        variables.setValue(value, of: name)
    }

    /// Puts every variable back to `store`, such as a copy taken before the first update.
    /// `deactivate()` keeps the variables, as Havok does.
    public func restoreVariables(_ store: BehaviorVariableStore) {
        variables = store
    }

    /// Writes a variable by index from inside the graph. A non-negative `bit`
    /// sets or clears that bit of the stored word.
    func writeVariable(_ value: BehaviorVariableValue, at index: Int, bit: Int = -1) {
        guard let current = variables.value(at: index) else { return }
        variablesWrittenThisUpdate.insert(index)
        guard bit >= 0 else {
            variables.setValue(value, at: index)
            return
        }
        guard bit < 32 else { return }
        let mask = 1 << bit
        let word = value.boolValue ? current.intValue | mask : current.intValue & ~mask
        variables.setValue(.int(Int32(truncatingIfNeeded: word)), at: index)
    }
}

extension BehaviorGraphInstance {
    /// Updates the graph by one step and compiles its nodes.
    nonisolated struct UpdateStep {
        let owner: BehaviorGraphInstance

        @discardableResult
        func update(deltaTime: Float) -> BehaviorUpdateResult {
            let root = owner.root
            let skeleton = owner.skeleton
            if !owner.isActive {
                owner.activate()
            }
            let step = deltaTime.isFinite ? max(deltaTime, 0) : 0
            owner.tally.noteUpdate()
            for event in owner.events.beginUpdate() {
                owner.eventLastSeen[event.id] = owner.tally.updatesRun
            }
            owner.time += step
            owner.searchGlobalWildcards()

            let previouslyReached = owner.reachedThisUpdate
            owner.reachedThisUpdate = []
            owner.activeStatesThisUpdate = []
            owner.stateTagThisUpdate = nil
            owner.nodeMemory.stateTags.beginUpdate()
            owner.gamebryoSequencesThisUpdate = []
            owner.synchronizedMarkThisUpdate = nil
            owner.referencedResults = [:]
            owner.pendingClipPhase = nil
            resetEventOutputs()
            owner.variablesWrittenThisUpdate = []
            owner.generatedThisUpdate = [:]
            let pose = skeleton.absolute(owner.evaluateGenerator(
                at: root,
                depth: 0,
                deltaTime: step
            ))
            owner.generatedThisUpdate = nil
            owner.activeStates = owner.activeStatesThisUpdate
            owner.stateTag = owner.stateTagThisUpdate
            owner.nodeMemory.stateTags.endUpdate()
            owner.gamebryoSequences = owner.gamebryoSequencesThisUpdate
            owner.raiseSequenceKeys(step: step)
            owner.synchronizedMark = owner.synchronizedMarkThisUpdate
            owner.deactivateNodes(previouslyReached.subtracting(owner.reachedThisUpdate))
            // The memo names the references this update ran; stale, it would keep a
            // later deactivation from stopping a child.
            owner.referencedResults = [:]

            let bones = withRestingRoot(pose.bones)
            // Before any complete update there is nothing to hold: no bones, so the caller
            // keeps what it draws instead of the rest pose.
            if owner.isWaitingForClip {
                return BehaviorUpdateResult(
                    bones: owner.lastCompleteBones ?? [], rootMotion: .identity,
                    firedEvents: owner.events.endUpdate(), unboundEvents: owner.unboundEvents,
                    unmatchedAnnotations: owner.unmatchedAnnotations
                )
            }
            owner.lastCompleteBones = bones
            return BehaviorUpdateResult(
                bones: bones,
                rootMotion: pose.rootMotion,
                firedEvents: owner.events.endUpdate(),
                unboundEvents: owner.unboundEvents,
                unmatchedAnnotations: owner.unmatchedAnnotations
            )
        }

        /// The root bone rests, except in a paired clip that draws its actor through it.
        private func withRestingRoot(_ bones: [HKABonePose]) -> [HKABonePose] {
            let skeleton = owner.skeleton
            let root = skeleton.rootBoneIndex
            let drawsRoot = owner.synchronizedMark?.drawsRoot(isHeld: owner.holdsSynchronizedClips)
            guard
                drawsRoot != true, bones.indices.contains(root),
                skeleton.referencePose.indices.contains(root)
            else { return bones }
            var bones = bones
            bones[root] = skeleton.referencePose[root]
            return bones
        }

        private func resetEventOutputs() {
            owner.unboundEvents = []
            owner.unmatchedAnnotations = []
            owner.pendingNestedStateIds = []
            owner.isWaitingForClip = false
            owner.physics.poweredRagdollControls = nil
            owner.physics.ragdollContactEvent = nil
            owner.physics.physicsRequests = BehaviorPhysicsRequests()
        }

        func compiledNode(at target: HKXPointerTarget) -> BehaviorCompiledNode? {
            let source = owner.source
            if let cached = owner.compiled[target] {
                return cached
            }
            guard let object = source.object(at: target) else {
                owner.compiled[target] = BehaviorCompiledNode?.none
                owner.tally.noteUndecodableObject(source.className(at: target))
                return nil
            }
            let references = object.references
            let bindingSet = references
                .first { $0.field == "m_variableBindingSet" }
                .flatMap { owner.object(at: $0.target, as: HKBVariableBindingSet.self) }
            let node = BehaviorCompiledNode(
                object: object,
                children: references.map(\.target),
                bindings: bindingSet.map(BehaviorCompiledBindings.init)
            )
            owner.compiled[target] = node
            return node
        }
    }
}
