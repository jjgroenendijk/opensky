// Runs the behaviour graph of each resident animated object: a trap, a door, a
// lever. Papyrus raises graph events by name and waits for the events a graph
// fires. The graph rules live in `BehaviorGraphInstance`.
// See docs/skyrim/animation/object-animation.md.

import Foundation
import OpenSkyActorPresentation
public import OpenSkyBehavior
import OpenSkyFormatsAnimation
public import OpenSkyFormatsMesh
public import OpenSkyGameData
import OpenSkyRendering
import OpenSkyRenderResources
public import OpenSkyWorldInterface

/// What the object coordinator reads from the session.
public protocol ObjectBehaviorWorld: AnyObject {
    /// The animated objects of every resident cell.
    func residentAnimatedObjects() -> [CellAnimatedObject]
    /// Each event a graph fires, in fire order.
    func objectGraphFired(_ event: String, from reference: UInt32)
    /// A wait that finished, by its token; true when its event fired.
    func animationWaitFinished(token: UInt64, fired: Bool)
}

public final class ObjectBehaviorCoordinator {
    final class Running {
        private(set) var object: CellAnimatedObject
        let instance: BehaviorGraphInstance
        let clips: InstallBehaviorClipSource
        /// The billboards and lag bones of the mesh, when its rig adds them.
        var animator: NIFNodeAnimator?
        /// The graph's own local bones, last published.
        var graphBones: [HKABonePose] = []
        /// Seconds each mesh sequence the graph plays has run. A sequence starts again
        /// when the graph comes back to it.
        var clocks = MeshSequenceClocks()
        /// Gives the emitters the moved bones; nil for an object without particles.
        private(set) lazy var particleRig = makeParticleRig()

        init(
            object: CellAnimatedObject,
            instance: BehaviorGraphInstance,
            clips: InstallBehaviorClipSource,
            time: Float
        ) {
            self.object = object
            self.instance = instance
            self.clips = clips
            animator = object.nodes?.nodes
                .map { NIFNodeAnimator(animation: $0.animation, time: time) }
        }

        /// A rebuilt cell brings a new pose buffer and rig for the same object. The graph
        /// keeps its state, so a script that waits for its end event still gets it. The clocks
        /// run on too, or a wall that broke would break again.
        func rebind(to rebuilt: CellAnimatedObject, time: Float) {
            object = rebuilt
            particleRig = makeParticleRig()
            animator = rebuilt.nodes?.nodes
                .map { NIFNodeAnimator(animation: $0.animation, time: time) }
            if rebuilt.nodes == nil, !graphBones.isEmpty {
                rebuilt.pose.publish(graphBones)
            }
        }

        private func makeParticleRig() -> EffectPoseRig? {
            object.particles.isEmpty ? nil
                : object.nodes ?? EffectPoseRig(nodes: nil, graph: object.asset.skeleton)
        }
    }

    struct Wait {
        let event: String
        let token: UInt64
    }

    /// Papyrus message tokens start at 1; animation waits use their own range.
    static let firstToken: UInt64 = 1 << 48

    weak let world: (any ObjectBehaviorWorld)?
    /// A closure, because the install is chosen after the app builds this coordinator.
    private let files: () -> (any GameFileSource)?
    private(set) var running: [UInt32: Running] = [:]
    private var waits: [UInt32: [Wait]] = [:]
    private var nextToken = firstToken
    /// The camera billboards turn to; nil leaves them at rest.
    private let viewer: () -> NIFBillboard.Viewer?
    /// Off holds every object in the pose it has; billboards keep turning.
    public var isEnabled = true
    /// The game clock the meshes' own node controllers share, as in
    /// `NodeControllerCoordinator.clock`.
    public private(set) var clock: Float = 0

    /// `settings` gives the persisted switch.
    public init(
        settings: PlayerSettingsStore? = nil,
        world: any ObjectBehaviorWorld,
        files: @escaping () -> (any GameFileSource)?,
        viewer: @escaping () -> NIFBillboard.Viewer? = { nil }
    ) {
        self.world = world
        self.files = files
        self.viewer = viewer
        if let settings {
            isEnabled = settings.bool(.objectAnimation)
        }
    }

    /// Starts graphs for new objects and drops departed ones. A rebuilt cell brings a new
    /// pose buffer; the object keeps its graph and poses the new buffer.
    public func sync() {
        let resident = world?.residentAnimatedObjects() ?? []
        var seen = Set<UInt32>()
        for object in resident where seen.insert(object.reference).inserted {
            if
                let current = running[object.reference],
                current.object.asset.projectPath == object.asset.projectPath
            {
                if current.object.pose !== object.pose {
                    current.rebind(to: object, time: clock)
                }
                continue
            }
            running[object.reference] = start(object)
        }
        for reference in running.keys where !seen.contains(reference) {
            running.removeValue(forKey: reference)
            for wait in waits.removeValue(forKey: reference) ?? [] {
                world?.animationWaitFinished(token: wait.token, fired: false)
            }
        }
    }

    /// Steps every graph in reference order and publishes the poses.
    public func tick(deltaTime: Float) {
        if isEnabled {
            clock += max(deltaTime, 0)
        }
        for reference in running.keys.sorted() {
            guard let entry = running[reference] else { continue }
            entry.clips.drain()
            guard isEnabled else {
                publishNodes(entry, deltaTime: 0)
                continue
            }
            let result = entry.instance.update(deltaTime: deltaTime)
            if !result.bones.isEmpty {
                entry.graphBones = result.bones
                if entry.object.nodes == nil {
                    entry.object.pose.publish(result.bones)
                }
            }
            publishNodes(entry, deltaTime: deltaTime)
            for name in result.firedEvents.compactMap(\.name) + result.unboundEvents {
                world?.objectGraphFired(name, from: reference)
                finishWaits(on: reference, event: name)
            }
        }
    }

    /// Raises `event` on the object's graph. False when the object has no graph
    /// or the graph declares no such event.
    @discardableResult
    public func send(_ event: String, to reference: UInt32) -> Bool {
        running[reference]?.instance.raiseEvent(named: event) ?? false
    }

    /// Sets a graph variable. False when the object has no graph or the graph lacks it.
    @discardableResult
    public func setVariable(
        _ value: BehaviorVariableValue, named name: String, on reference: UInt32
    ) -> Bool {
        running[reference]?.instance.setVariable(value, named: name) ?? false
    }

    /// A graph variable, or nil when the object has no graph or the graph lacks it.
    public func variable(named name: String, on reference: UInt32) -> BehaviorVariableValue? {
        running[reference]?.instance.variable(named: name)
    }

    /// A token answered through `ObjectBehaviorWorld.animationWaitFinished` when the graph fires
    /// `event`.
    /// Nil when the object runs no graph, so the caller can fall back.
    public func awaitEvent(_ event: String, on reference: UInt32) -> UInt64? {
        guard running[reference] != nil else { return nil }
        let token = nextToken
        nextToken += 1
        waits[reference, default: []].append(Wait(event: event, token: token))
        return token
    }

    /// One row per running object, in reference order.
    public var rows: [ObjectAnimationRow] {
        running.keys.sorted().compactMap { reference in
            guard let entry = running[reference] else { return nil }
            var row = ObjectAnimationRow(
                reference: reference,
                project: entry.object.asset.projectPath,
                events: entry.object.asset.eventNames,
                activeState: entry.instance.activeStates.last?.stateName
            )
            row.activeStates = entry.instance.activeStates.compactMap(\.stateName)
            row.isWaitingForClip = entry.instance.isWaitingForClip
            row.particles = entry.object.particles.map { ObjectParticleRow($0.playback) }
            return row
        }
    }

    private func start(_ object: CellAnimatedObject) -> Running {
        var load: @Sendable (String) throws -> SplineBehaviorClip = { path in
            throw BehaviorProjectAssetError.missing(path)
        }
        if let files = files() {
            load = InstallBehaviorClipSource.load(fileSystem: files)
        }
        let worker = SerialAssetLoadWorker<String, SplineBehaviorClip>(load: load)
        let clips = InstallBehaviorClipSource(project: object.asset, worker: worker)
        // An object never walks: bone 0 is a blade or a door leaf, so no bone is
        // the root whose travel is taken out of the pose.
        let instance = BehaviorGraphInstance(
            graph: object.asset.behavior,
            in: object.asset.objectGraph,
            skeleton: BehaviorSkeleton(object.asset.skeleton, rootBoneIndex: -1),
            clips: clips
        )
        instance.characterProperties = object.asset.characterProperties
        instance.sequenceClock = GamebryoSequenceClock(
            timings: GamebryoSequenceTiming.byName(object.nodes?.nodes?.sequences ?? [])
        )
        instance.activate()
        instance.prefetchReachableClips()
        return Running(object: object, instance: instance, clips: clips, time: clock)
    }

    /// Steps the mesh's own lag bones, turns its billboards, and publishes the merged rig.
    private func publishNodes(_ entry: Running, deltaTime: Float) {
        let placement = entry.object.placement
        let played = entry.instance.playedSequences
        let running = entry.clocks.play(
            played, of: entry.object.nodes?.nodes, on: &entry.animator,
            deltaTime: deltaTime
        )
        entry.object.materials?.play(running)
        entry.object.particles.forEach { $0.play(played) }
        guard let rig = entry.object.nodes else {
            moveParticles(of: entry, bones: entry.particleRig?.bonePoses(
                graph: entry.graphBones, animator: nil
            ))
            return
        }
        entry.animator?.step(
            deltaTime: deltaTime, placement: NodeControllerCoordinator.transform(placement)
        )
        if let camera = viewer() {
            entry.animator?.face(camera.local(to: placement))
        }
        let bones = rig.bonePoses(graph: entry.graphBones, animator: entry.animator)
        entry.object.pose.publish(bones)
        moveParticles(of: entry, bones: bones)
    }

    private func moveParticles(of entry: Running, bones: [HKABonePose]?) {
        guard let rig = entry.particleRig, let bones else { return }
        let deltas = rig.nodeDeltas(bones)
        for system in entry.object.particles {
            system.move(with: entry.object.placement, nodeDeltas: deltas)
        }
    }

    private func finishWaits(on reference: UInt32, event: String) {
        guard var pending = waits[reference] else { return }
        let done = pending.filter { $0.event.caseInsensitiveCompare(event) == .orderedSame }
        pending.removeAll { $0.event.caseInsensitiveCompare(event) == .orderedSame }
        waits[reference] = pending.isEmpty ? nil : pending
        for wait in done {
            world?.animationWaitFinished(token: wait.token, fired: true)
        }
    }
}
