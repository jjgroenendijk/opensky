// Runs the behaviour graph an effect's art model or a worn armour addon names, and passes
// the actor's animation events on to it. A hand or shout effect waits for the actor's
// release event this way. See docs/skyrim/animation/effect-graphs.md.

import Foundation
import OpenSkyActorPresentation
import OpenSkyBehavior
public import OpenSkyEffects
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
public import simd

/// What the effect graph coordinator reads from the session.
@MainActor
public protocol EffectGraphWorld: AnyObject {
    /// Every live effect that draws an art model, and every worn armour addon model.
    func attachedSubGraphs() -> [AttachedSubGraph]
    /// The actor as its sub-graphs read it; nil when the actor is not loaded.
    func character(of actor: ReferenceKey) -> SubGraphCharacter?
    /// Places the own bones of the bow an actor holds, in the space of the bow's root.
    func bendModelBones(_ bones: [String: float4x4], of actor: ReferenceKey)
    /// Each event a sub-graph fires, with the actor it is on.
    func effectGraphFired(_ event: String, from actor: ReferenceKey)
}

@MainActor
public final class EffectGraphCoordinator {
    final class Running {
        let attachment: AttachedSubGraph
        let project: String
        let instance: BehaviorGraphInstance
        var lastEvent: String?
        var takenCount = 0
        /// Every event the graph gave so far, in lower case.
        private(set) var sent: Set<String> = []
        /// The graph's newest pose, in the bone order of `skeleton`.
        var bones: [HKABonePose] = []
        /// The attach values are set once, at the first step the actor is loaded.
        var hasAttachValues = false
        /// The actor's rig as the last step read it, and the bones this graph moves on it.
        var actorRig: SubGraphActorRig?
        var boneMap: SubGraphBoneMap?
        /// An armour addon graph moves its actor's bones only with this flag of its mesh.
        let controlsBaseSkeleton: Bool

        init(
            attachment: AttachedSubGraph, project: String, instance: BehaviorGraphInstance,
            controlsBaseSkeleton: Bool
        ) {
            self.attachment = attachment
            self.project = project
            self.instance = instance
            self.controlsBaseSkeleton = controlsBaseSkeleton
        }

        /// The graph gave the event that ends the art
        /// (docs/skyrim/sky/weather-events.md#how-the-effect-stops).
        var hasEnded: Bool {
            sent.contains("endanim")
        }

        func note(_ events: [String]) {
            for event in events {
                sent.insert(event.lowercased())
            }
        }

        /// Raises the event when the graph declares it.
        func take(_ event: String) -> Bool {
            guard instance.raiseEvent(named: event) else { return false }
            lastEvent = event
            takenCount += 1
            return true
        }
    }

    enum ModelState {
        case loading
        case ready(EffectGraphProject)
        /// The model names no graph, or its graph failed to load.
        case noGraph
    }

    weak let world: (any EffectGraphWorld)?
    /// A closure, because the install is chosen after the app builds this coordinator.
    private let files: () -> (any GameFileSource)?
    private var loader: SerialAssetLoadWorker<String, LoadedEffectGraphProject?>?
    private(set) var models: [String: ModelState] = [:]
    private(set) var running: [SubGraphID: Running] = [:]
    /// How far each effect's graph moves on before its first step.
    private var skips: [Int: Float] = [:]
    /// The step length of a skip.
    private static let skipStep: Float = 1 / 30
    /// The pose buffers an armour addon graph moved at the last step, by actor.
    var overlaidPoses: [ReferenceKey: SkinnedPoseBuffer] = [:]
    /// Off stops every effect graph; the effects still draw.
    public var isEnabled = true {
        didSet {
            if !isEnabled {
                running.removeAll()
            }
        }
    }

    public init(world: any EffectGraphWorld, files: @escaping () -> (any GameFileSource)?) {
        self.world = world
        self.files = files
    }

    /// Sends an actor's event to every sub-graph on that actor, in sub-graph order. A
    /// graph that does not declare the event ignores it. True when a graph took it.
    @discardableResult
    public func deliver(_ event: String, from actor: ReferenceKey) -> Bool {
        var taken = false
        for entry in graphs(on: actor) where entry.take(event) {
            taken = true
        }
        return taken
    }

    /// How far the graph of effect `id`, which draws `path`, is. Without an install no model
    /// loads, so there is nothing to wait for.
    public func status(ofEffect id: Int, model path: String) -> EffectGraphStatus {
        if let entry = running[.effect(id)] {
            return .running(ended: entry.hasEnded)
        }
        guard isEnabled, modelLoader() != nil else { return .noGraph }
        if case .noGraph = models[path] {
            return .noGraph
        }
        return .loading
    }

    /// Sends an event to one effect's graph. False when it has none or does not declare it.
    public func raise(_ event: String, onEffect id: Int) -> Bool {
        running[.effect(id)]?.take(event) ?? false
    }

    /// Whether the graph of effect `id` has given `event` since it started.
    public func hasSent(_ event: String, fromEffect id: Int) -> Bool {
        running[.effect(id)]?.sent.contains(event.lowercased()) ?? false
    }

    public func skip(_ seconds: Float, onEffect id: Int) {
        guard seconds.isFinite, seconds > 0 else { return }
        skips[id] = seconds
    }

    /// Steps `entry` through the time a load skips, in short steps so each event comes.
    private func passSkip(of id: SubGraphID, _ entry: Running) {
        guard case let .effect(effect) = id, let left = skips.removeValue(forKey: effect) else {
            return
        }
        for _ in 0 ..< Int(left / Self.skipStep) {
            let result = entry.instance.update(deltaTime: Self.skipStep)
            entry.note(
                result.firedEvents.compactMap(\.name) + result.unboundEvents
                    + entry.instance.passedSequenceKeys
            )
        }
    }

    /// `Actor.SetSubGraphFloatVariable`: sets the variable on every sub-graph of the actor
    /// that declares it. True when one did.
    @discardableResult
    public func setSubGraphVariable(_ value: Float, named name: String, on actor: ReferenceKey)
        -> Bool
    {
        var taken = false
        for entry in graphs(on: actor) where entry.instance.setVariable(.real(value), named: name) {
            taken = true
        }
        return taken
    }

    func hasSubGraphs(on actor: ReferenceKey) -> Bool {
        running.values.contains { $0.attachment.actor == actor }
    }

    private func graphs(on actor: ReferenceKey) -> [Running] {
        running.keys.sorted().compactMap { id in
            running[id].flatMap { $0.attachment.actor == actor ? $0 : nil }
        }
    }

    /// Takes finished loads, starts graphs for new effects, drops ended ones, and steps
    /// each graph in effect order.
    public func tick(deltaTime: Float) {
        drainLoads()
        guard isEnabled, let world else { return }
        sync(world.attachedSubGraphs())
        for case let .ready(project) in models.values {
            project.clips.drain()
        }
        guard deltaTime > 0 else { return }
        for id in running.keys.sorted() {
            guard let entry = running[id] else { continue }
            prepare(entry, world: world)
            passSkip(of: id, entry)
            let result = entry.instance.update(deltaTime: deltaTime)
            if !result.bones.isEmpty {
                entry.bones = result.bones
            }
            let names = result.firedEvents.compactMap(\.name) + result.unboundEvents
            entry.note(names + entry.instance.passedSequenceKeys)
            guard let actor = entry.attachment.actor else { continue }
            for name in names {
                world.effectGraphFired(name, from: actor)
            }
        }
        poseArmorAddons()
        poseWeapons(world)
    }

    /// Runs an activated graph for one model, such as a test's synthetic one.
    func start(
        _ attachment: AttachedSubGraph, project: String, instance: BehaviorGraphInstance,
        controlsBaseSkeleton: Bool = true
    ) {
        running[attachment.id] = Running(
            attachment: attachment, project: project, instance: instance,
            controlsBaseSkeleton: controlsBaseSkeleton
        )
    }

    /// The rig an effect model's graph poses: nil while the model loads, which this starts,
    /// and `.some(nil)` when the model names no graph.
    func graphSkeleton(forModel path: String) -> HKASkeleton?? {
        if let project = project(forModel: path) {
            return .some(project.asset.skeleton)
        }
        if case .noGraph = models[path] {
            return .some(nil)
        }
        return nil
    }

    /// The newest pose of an effect's graph, in the bone order of its model's rig.
    public func pose(ofEffect id: Int) -> [HKABonePose] {
        running[.effect(id)]?.bones ?? []
    }

    /// The NIF sequences the effect's graph played at its last step, in walk order.
    public func sequences(ofEffect id: Int) -> [PlayedSequence] {
        running[.effect(id)]?.instance.playedSequences ?? []
    }

    /// One row per running sub-graph, in sub-graph order.
    public var rows: [EffectGraphRow] {
        running.keys.sorted().compactMap { id in
            guard let entry = running[id] else { return nil }
            return EffectGraphRow(
                id: id, anchor: entry.attachment.anchor,
                name: entry.attachment.name, project: entry.project,
                activeState: entry.instance.activeStates.last?.stateName,
                lastEvent: entry.lastEvent, takenCount: entry.takenCount,
                sequences: entry.instance.gamebryoSequences
            )
        }
    }

    private func sync(_ attached: [AttachedSubGraph]) {
        var seen = Set<SubGraphID>()
        for attachment in attached {
            seen.insert(attachment.id)
            if
                running[attachment.id] == nil,
                let project = project(forModel: attachment.modelPath)
            {
                start(
                    attachment, project: project.asset.projectPath, instance: project.instance(),
                    controlsBaseSkeleton: project.controlsBaseSkeleton
                )
            }
            for (name, value) in attachment.variables {
                running[attachment.id]?.instance.setVariable(.real(value), named: name)
            }
        }
        for id in running.keys where !seen.contains(id) {
            running.removeValue(forKey: id)?.instance.deactivate()
        }
    }

    // MARK: - Loading

    /// The ready project of a model, or nil while it loads or when it names none.
    private func project(forModel path: String) -> EffectGraphProject? {
        switch models[path] {
        case let .ready(project): return project
        case .loading, .noGraph: return nil
        case nil:
            guard let loader = modelLoader() else { return nil }
            models[path] = .loading
            loader.submit(path, priority: .needed)
            return nil
        }
    }

    private func modelLoader() -> SerialAssetLoadWorker<String, LoadedEffectGraphProject?>? {
        if let loader {
            return loader
        }
        guard let files = files() else { return nil }
        let loader = SerialAssetLoadWorker<String, LoadedEffectGraphProject?>(
            queue: AssetLoadQueue.background, load: LoadedEffectGraphProject.load(files)
        )
        self.loader = loader
        return loader
    }

    private func drainLoads() {
        guard let loader, let files = files() else { return }
        for completion in loader.takeFinished() {
            switch completion.result {
            case let .success(loaded?):
                models[completion.key] = .ready(EffectGraphProject(loaded, files: files))
            case .success(nil), .failure:
                models[completion.key] = .noGraph
            }
        }
    }
}
