// Runs the behaviour graph of each loaded NPC and creature, as the player's runs. The
// race names the graph project; one decode per project is shared by every actor of
// it. The rules live in `ActorGraphCore`. See docs/skyrim/animation/actor-graphs.md.

import Foundation
public import OpenSkyBehavior
public import OpenSkyConditions
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// One loaded actor that can run a graph.
nonisolated public struct ActorGraphCandidate: Equatable, Sendable {
    public let key: ReferenceKey
    /// The race's behaviour graph project, as an archive path.
    public let projectPath: String
    public let feet: SIMD3<Float>
    /// The placement's Z rotation.
    public let rotationZ: Float
    /// The NPC weight, 0 (thin) to 100 (heavy).
    public let weight: Float
    /// The reference's scale: a larger actor keeps its fine bones further away.
    public let scale: Float
    /// In the air, so its graph steps at any distance.
    public var isFlying = false
    /// The weapon adjust of the worn armour.
    public var wornWeaponAdjust: Float = 0
    /// Nil while something else than its walk carries the actor, such as a flight.
    public var footing: ActorFooting?

    public init(
        key: ReferenceKey, projectPath: String, feet: SIMD3<Float>, rotationZ: Float,
        weight: Float = 50, scale: Float = 1
    ) {
        self.scale = scale
        self.key = key
        self.projectPath = projectPath
        self.feet = feet
        self.rotationZ = rotationZ
        self.weight = weight
    }
}

nonisolated extension ActorGraphCandidate {
    /// Where the actor stands, as its graph sees it.
    var placement: float4x4 {
        var matrix = float4x4(ActorGraphCore.worldRotation(placementRotationZ: rotationZ))
        matrix.columns.0 *= scale
        matrix.columns.1 *= scale
        matrix.columns.2 *= scale
        matrix.columns.3 = SIMD4(feet, 1)
        return matrix
    }
}

/// What the actor graph coordinator reads from the session.
@MainActor
public protocol ActorGraphWorld: AnyObject {
    /// Every loaded, living actor whose race names a graph.
    func actorGraphCandidates() -> [ActorGraphCandidate]
    /// Whether a loading screen covers the world.
    var isActorGraphWorldCovered: Bool { get }
    /// Where the cutoff distance is measured from. Nil steps every graph at full rate.
    var actorGraphViewer: SIMD3<Float>? { get }
    /// The graph event of a movement action, or nil when its idles refuse it.
    func locomotionEvent(
        _ action: LocomotionAction, of actor: ReferenceKey, facts: LocomotionActionFacts
    ) -> String?
    /// Each event a graph fires, by actor, in fire order.
    func actorGraphFired(_ event: String, from actor: ReferenceKey)
    /// The declared events of one update, each payload after a dot, in fire order.
    func actorGraphSentObjectEvents(_ events: [String], from actor: ReferenceKey)
    /// A wait that finished, by its token; true when its event fired.
    func animationWaitFinished(token: UInt64, fired: Bool)
    /// Moves a standing actor by its graph's root motion. A walking actor ignores it.
    func applyRootMotion(_ step: ActorRootMotionStep, to actor: ReferenceKey)
    /// An actor whose 3D loaded but whose graph project failed: it runs the embedded
    /// weapon check (docs/skyrim/formats/item-records.md).
    func actorLoadedWithoutGraph(_ actor: ReferenceKey, hasNode: (String) -> Bool)
}

/// A project decoded off the main actor, with its behaviour folder indexed.
nonisolated struct LoadedActorGraphProject: Sendable {
    let asset: BehaviorProjectAsset
    let referencePaths: [String: String]
    /// From the `skeleton.nif` beside the rig.
    let boneLOD: ActorBoneLOD?
    /// This project's tables in `speeddatasinglefile.txt`, for its speed samplers.
    let speedSamples: SpeedSampleProject?
    let clipSets: ProjectClipSets?

    static func load(_ files: any GameFileSource) -> @Sendable (String) throws -> Self {
        let library = ClipSetLibrary(files: files)
        return { path in
            let asset = try BehaviorProjectAsset.load(
                fileSystem: files, projectPath: path
            )
            let references = InstallBehaviorReferenceSource.index(
                files, rootPath: asset.behaviorPath
            )
            return Self(
                asset: asset, referencePaths: references, boneLOD: boneLOD(of: asset, files),
                speedSamples: SpeedSampleProject.load(forProject: path, from: files),
                clipSets: library.sets(ofProject: path, clipPaths: asset.clipPaths)
            )
        }
    }

    static func boneLOD(
        of asset: BehaviorProjectAsset,
        _ files: any GameFileSource
    ) -> ActorBoneLOD? {
        guard asset.rigPath.hasSuffix(".hkx") else { return nil }
        let nifPath = String(asset.rigPath.dropLast(4)) + ".nif"
        guard
            let data = attempt({ try files.contents(forPath: nifPath) }),
            let bones = attempt({ try NIFNodeAnimationDecoder.animation(of: NIFFile(data: data)) })?
                .boneLOD?.bones
        else { return nil }
        return ActorBoneLOD(bones: bones, rig: asset.skeleton)
    }
}

@MainActor
public final class ActorGraphCoordinator {
    /// Each actor's animation playback; the composition root answers it from the streamer.
    public var actorPlayback: (ReferenceKey) -> ActorAnimationPlayback? = { _ in nil }
    enum ProjectState {
        case loading
        case ready(Project)
        case failed(String)
    }

    final class Running {
        let project: Project
        let instance: BehaviorGraphInstance
        let pose = SkinnedPoseBuffer()
        weak var playback: ActorAnimationPlayback?
        /// The drive's motion, and the motion the graph last heard about.
        var motion = ActorGraphMotion.still
        var shown = ActorGraphMotion.still
        /// The stance `Actor.StartSneaking` asked for, for the next step alone.
        var sneakOnce: Bool?
        var gait = ActorGraphGait()
        var pendingEvents: [String] = []
        /// The actions of the change the next update shows, and the stance before it.
        var pendingActions: [LocomotionAction] = []
        /// What the next step performs after an instant idle stop.
        var actionAfterStop: LocomotionAction?
        /// The event that holds or releases the movement blend in the next update.
        var pendingHold: String?
        var hold = MovementBlendHold()
        var heading = MovementHeading()
        /// The velocity the drive asked for at the last step.
        var wishedVelocity = SIMD2<Float>()
        var wasSneaking = false
        /// What carried the actor at the last step.
        var footing = ActorFooting()
        /// Events raised before the graph heard the drive stop, for the update after it.
        var afterStop: [String] = []
        var lastFeet: SIMD3<Float>?
        var lastRotation: Float?
        var sinceStep: Float = 0
        var steps = 0
        var rate = ActorGraphStepRate.full
        var recentEvents: [String] = []
        /// The last published pose, which bone LOD holds bones in.
        var lastBones: [HKABonePose] = []
        /// Root travel since a reader last took it; nil while nobody reads it.
        var rootTravel: GraphRootTravel?
        /// The first rig bone bone LOD held at the last step.
        var heldFromBone: Int?
        /// The player's mount drive steps this graph while it is lent.
        var isLent = false
        /// The graph tagged the drunk state on the last step.
        var isDrunk = false
        /// The name of each `iState_*` value, which names a movement type.
        let stateNames: [Int32: String]

        init(project: Project, instance: BehaviorGraphInstance) {
            self.project = project
            self.instance = instance
            stateNames = ActorGraphCore.stateNames(of: instance)
        }
    }

    /// How many fired events the readout keeps per actor.
    public static let recentEventLimit = 12
    /// Papyrus message tokens start at 1 and object graph waits at 2^48; actor waits
    /// use the range above both.
    static let firstToken: UInt64 = 1 << 56

    weak let world: (any ActorGraphWorld)?
    /// A closure, because the install is chosen after the app builds this coordinator.
    private let files: () -> (any GameFileSource)?
    private var loader: SerialAssetLoadWorker<String, LoadedActorGraphProject>?
    var projects: [String: ProjectState] = [:]
    private(set) var running: [ReferenceKey: Running] = [:]
    /// Drive changes that arrived before the actor's graph started.
    var motions: [ReferenceKey: ActorGraphMotion] = [:]
    /// The actors whose package keeps them sneaking, standing or moving. Every drive
    /// update keeps them in the sneak stance, whatever gait the mover walks at.
    var packageSneaking: Set<ReferenceKey> = []
    /// The variables of each graph that stopped while its actor stayed loaded.
    var lastVariables: [ReferenceKey: BehaviorVariableStore] = [:]
    /// What a save kept of the graphs that have not started yet.
    var waitingGraphs: [ReferenceKey: SavedActorGraphs] = [:]
    /// Loaded actors whose graph project failed.
    private(set) var graphless: Set<ReferenceKey> = []
    private(set) var fullRateCount = 0
    private(set) var reducedRateCount = 0

    /// Off returns every actor to its clips.
    public var isEnabled = true {
        didSet {
            if !isEnabled {
                stopAll()
            }
        }
    }

    /// The actors of a loaded save come up without a wait for their clips, until its loading
    /// screen closes (docs/skyrim/animation/clip-loading.md#when-an-actor-holds-them).
    private var isBehindSave = false
    public var cutoff = ActorGraphCutoff.standard
    /// Papyrus `Debug.SetFootIK`, for every actor graph.
    public var footIk = true
    private var waits: [ReferenceKey: [(event: String, token: UInt64)]] = [:]
    private var nextToken = firstToken

    public init(world: any ActorGraphWorld, files: @escaping () -> (any GameFileSource)?) {
        self.world = world
        self.files = files
    }

    /// A save was restored.
    public func saveLoaded() {
        isBehindSave = true
    }

    /// Takes finished project loads, starts graphs for new actors, drops departed ones,
    /// and steps each graph the cutoff allows, in key order.
    public func tick(deltaTime: Float) {
        drainProjects()
        fullRateCount = 0
        reducedRateCount = 0
        guard isEnabled, let world else { return }
        let candidates = world.actorGraphCandidates().sorted { $0.key < $1.key }
        sync(candidates)
        if !world.isActorGraphWorldCovered {
            isBehindSave = false
        }
        for case let .ready(project) in projects.values {
            project.clips.drain()
        }
        guard deltaTime > 0 else { return }
        let viewer = world.actorGraphViewer
        for candidate in candidates {
            guard let entry = running[candidate.key], !entry.isLent else { continue }
            let distance = viewer.map { simd_distance($0, candidate.feet) } ?? 0
            guard let interval = cutoff.stepInterval(
                atDistance: distance, isFlying: candidate.isFlying
            ) else {
                entry.rate = .stopped
                entry.sinceStep = 0
                continue
            }
            entry.rate = interval == 0 ? .full : .reduced
            entry.sinceStep += deltaTime
            guard entry.sinceStep >= interval else { continue }
            let lodDistance = viewer.map {
                ActorBoneLOD.distance(from: $0, to: candidate.feet, scale: candidate.scale)
            } ?? 0
            step(entry, candidate, actor: candidate.key, lodDistance: lodDistance)
            entry.sinceStep = 0
            if interval == 0 {
                fullRateCount += 1
            } else {
                reducedRateCount += 1
            }
        }
    }

    /// A token answered through `ActorGraphWorld.animationWaitFinished` when the actor's graph
    /// fires `event`.
    /// Nil when the actor runs no graph, so the caller can fall back.
    public func awaitEvent(_ event: String, on actor: ReferenceKey) -> UInt64? {
        guard running[actor] != nil else { return nil }
        let token = nextToken
        nextToken += 1
        waits[actor, default: []].append((event, token))
        return token
    }

    // MARK: - Starting and stopping

    private func sync(_ candidates: [ActorGraphCandidate]) {
        var seen = Set<ReferenceKey>()
        graphless = []
        for candidate in candidates {
            seen.insert(candidate.key)
            let playback = actorPlayback(candidate.key)
            if playback?.lagBones != nil {
                playback?.placement = candidate.placement
            }
            if let entry = running[candidate.key] {
                if entry.playback !== playback {
                    // A rebuilt cell brings a new playback; the graph keeps running.
                    entry.playback = playback
                    playback?.attachGraph(skeleton: entry.project.asset.skeleton, pose: entry.pose)
                }
                continue
            }
            guard let playback, let project = project(at: candidate.projectPath) else {
                if let playback, case .failed = projects[candidate.projectPath] {
                    world?.actorLoadedWithoutGraph(candidate.key) { playback.hasNode(named: $0) }
                    graphless.insert(candidate.key)
                }
                continue
            }
            running[candidate.key] = start(project, on: playback, actor: candidate.key)
        }
        for key in running.keys where !seen.contains(key) {
            stop(key)
        }
        dropLastVariables(of: seen)
    }

    private func start(
        _ project: Project, on playback: ActorAnimationPlayback, actor: ReferenceKey
    ) -> Running {
        let instance = BehaviorGraphInstance(
            graph: project.asset.behavior, in: project.asset.objectGraph,
            skeleton: project.skeleton, clips: project.clips, objects: project.objects
        )
        instance.references = project.references
        instance.characterProperties = project.asset.characterProperties
        instance.speedSamples = project.speedSamples
        instance.activate()
        instance.clipSets = project.clipSets.map {
            ActorClipSets(project: $0, source: project.clips, waits: !isBehindSave)
        }
        project.startClipNames = instance.holdStartClips(project.startClipNames)
        let entry = Running(project: project, instance: instance)
        entry.playback = playback
        entry.motion = motions[actor] ?? .still
        putSavedGraph(in: entry, of: actor)
        playback.attachGraph(skeleton: project.asset.skeleton, pose: entry.pose)
        return entry
    }

    func stop(_ actor: ReferenceKey) {
        guard let entry = running.removeValue(forKey: actor) else { return }
        // A corpse and a rider run no graph here, but the game still reads theirs.
        lastVariables[actor] = entry.instance.variables
        entry.instance.deactivate()
        entry.playback?.detachGraph()
        // A body rebuilt since the last step already took the graph over.
        actorPlayback(actor)?.detachGraph()
        for wait in waits.removeValue(forKey: actor) ?? [] {
            world?.animationWaitFinished(token: wait.token, fired: false)
        }
    }

    // MARK: - Stepping

    private func step(
        _ entry: Running, _ candidate: ActorGraphCandidate, actor: ReferenceKey,
        lodDistance: Float
    ) {
        let seconds = entry.sinceStep
        let wasMoving = entry.shown.isMoving
        let input = entry.stepInput(for: candidate, seconds: seconds)
        let instance = entry.instance
        for (name, value) in ActorGraphCore.variables(input) {
            instance.setVariable(value, named: name)
        }
        instance.characterContext = BehaviorCharacterContext(
            worldPosition: candidate.feet,
            worldRotation: ActorGraphCore.worldRotation(placementRotationZ: candidate.rotationZ),
            scale: candidate.scale, footIk: footIk
        )
        performActions(of: entry, candidate)
        for event in entry.pendingEvents {
            instance.raiseEvent(named: event)
        }
        entry.pendingEvents = []
        // Held events follow the update that heard the stop, or go now if the drive moved on.
        if !wasMoving || entry.shown.isMoving {
            entry.afterStop.forEach { instance.raiseEvent(named: $0) }
            entry.afterStop = []
        }
        let result = instance.update(deltaTime: seconds)
        if let travel = entry.rootTravel {
            entry.rootTravel = travel + ActorGraphRootMotion.travel(
                result.rootMotion, heading: candidate.rotationZ, scale: candidate.scale
            )
        }
        applyRootMotion(result.rootMotion, of: instance, to: candidate)
        entry.steps += 1
        entry.noteStateTag()
        if !result.bones.isEmpty {
            entry.heldFromBone = entry.project.boneLOD?.firstHeldBone(atDistance: lodDistance)
            entry.lastBones = ActorBoneLOD.holding(
                result.bones, previous: entry.lastBones, from: entry.heldFromBone
            )
            entry.pose.publish(entry.lastBones)
        }
        world?.actorGraphSentObjectEvents(result.firedEvents.compactMap(\.text), from: actor)
        report(
            HitFrameEvent.heardNames(result.firedEvents, unbound: result.unboundEvents),
            from: actor
        )
        warnDropped(result.unmatchedAnnotations, by: entry)
    }

    /// Sends the events an actor's graph fired to the readout, the listeners, and the waits.
    public func report(_ names: [String], from actor: ReferenceKey) {
        guard !names.isEmpty, let entry = running[actor] else { return }
        entry.recentEvents = Array((entry.recentEvents + names).suffix(Self.recentEventLimit))
        for name in names {
            world?.actorGraphFired(name, from: actor)
            HitFrameEvent.scriptNames(of: name).forEach { finishWaits(on: actor, event: $0) }
        }
    }
}

// MARK: - Projects

extension ActorGraphCoordinator {
    /// The ready project, or nil while it loads or after it failed.
    private func project(at path: String) -> Project? {
        switch projects[path] {
        case let .ready(project): return project
        case .loading, .failed: return nil
        case nil:
            guard let loader = projectLoader() else { return nil }
            projects[path] = .loading
            loader.submit(path, priority: .needed)
            return nil
        }
    }

    private func projectLoader() -> SerialAssetLoadWorker<String, LoadedActorGraphProject>? {
        if let loader {
            return loader
        }
        guard let files = files() else { return nil }
        let loader = SerialAssetLoadWorker<String, LoadedActorGraphProject>(
            queue: AssetLoadQueue.background, load: LoadedActorGraphProject.load(files)
        )
        self.loader = loader
        return loader
    }

    private func drainProjects() {
        guard let loader, let files = files() else { return }
        for completion in loader.takeFinished() {
            switch completion.result {
            case let .success(loaded):
                projects[completion.key] = .ready(Project(loaded, files: files))
            case let .failure(failure):
                projects[completion.key] = .failed(failure.reason)
            }
        }
    }
}

extension ActorGraphCoordinator {
    private func finishWaits(on actor: ReferenceKey, event: String) {
        guard let pending = waits[actor] else { return }
        let matches = { (wait: (event: String, token: UInt64)) in
            wait.event.caseInsensitiveCompare(event) == .orderedSame
        }
        let left = pending.filter { !matches($0) }
        waits[actor] = left.isEmpty ? nil : left
        for wait in pending where matches(wait) {
            world?.animationWaitFinished(token: wait.token, fired: true)
        }
    }
}

/// A running graph's variables, as a condition reads them.
nonisolated struct ActorGraphVariables: GraphVariableReading {
    let store: BehaviorVariableStore

    func graphVariableInt(_ name: String) -> Int? {
        store.value(of: name)?.intValue
    }

    func graphVariableFloat(_ name: String) -> Float? {
        store.value(of: name)?.realValue
    }
}

extension ActorGraphCoordinator {
    /// One project's shared decode, clips, and behaviour references.
    final class Project {
        let asset: BehaviorProjectAsset
        let clips: InstallBehaviorClipSource
        let references: InstallBehaviorReferenceSource
        let skeleton: BehaviorSkeleton
        let boneLOD: ActorBoneLOD?
        let speedSamples: SpeedSampleProject?
        let clipSets: ProjectClipSets?
        /// One decode of the graph file for every actor of the race.
        let objects: SharedBehaviorObjectSource
        /// The clips every actor of the race starts with, once the first one looked.
        var startClipNames: [String]?
        /// The dropped clip events this project has warned about, lowercased.
        var warnedDrops: Set<String> = []

        init(_ loaded: LoadedActorGraphProject, files: any GameFileSource) {
            asset = loaded.asset
            objects = SharedBehaviorObjectSource(graph: loaded.asset.objectGraph)
            let worker = SerialAssetLoadWorker<String, SplineBehaviorClip>(
                queue: AssetLoadQueue.clips,
                load: InstallBehaviorClipSource.load(fileSystem: files)
            )
            clips = InstallBehaviorClipSource(project: loaded.asset, worker: worker)
            references = InstallBehaviorReferenceSource(
                fileSystem: files, pathsByName: loaded.referencePaths
            )
            skeleton = loaded.asset.behaviorSkeleton
            boneLOD = loaded.boneLOD
            speedSamples = loaded.speedSamples
            clipSets = loaded.clipSets
        }
    }
}
