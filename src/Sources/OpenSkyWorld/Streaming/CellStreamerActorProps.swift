// Idle props on live actors. A prop is drawn beside its actor's cell scene, not
// baked into it, so starting or ending an idle rebuilds no cell. A rebuilt cell
// brings a new actor playback, and the next view scene binds the prop to it.

import OpenSkyActorPresentation
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyPlayer
public import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkyTerrain
public import OpenSkyWorldInterface

/// One prop on an actor. `model` is nil while the build queue loads it.
nonisolated public struct ActorPropDraw {
    public var prop: ActorPropAttachment
    public var model: RenderModel?
    /// The prop's keys in the builder's caches, evicted when the prop goes.
    public var assets: CellAssets
    /// A player's prop that hangs on the first-person arms.
    var isOnArms = false

    public init(
        prop: ActorPropAttachment,
        model: RenderModel? = nil,
        assets: CellAssets = .init()
    ) {
        self.prop = prop
        self.model = model
        self.assets = assets
    }

    var isDrawn: Bool {
        prop.isShown && model != nil
    }
}

nonisolated extension ActorPropAttachment {
    /// The same model on the same bone, shown or hidden.
    func isSameObject(as other: Self) -> Bool {
        modelPath == other.modelPath && bone == other.bone
    }
}

extension CellStreamer.PropSteps {
    /// Replaces the props of a resident actor. A prop it keeps does not load again.
    public func setActorProps(_ props: [ActorPropAttachment], on actor: FormID) {
        let before = streamer.doorState.actorProps[actor] ?? []
        guard before.map(\.prop) != props else { return }
        let skeleton = Self.isPlayer(actor)
            ? playerSkeletonPath
            : residentActorPlayback(for: actor)?.clip.skeletonMeshPath
        let after: [ActorPropDraw] = skeleton == nil ? [] : props.map { prop in
            var draw = before.first { $0.prop.isSameObject(as: prop) } ?? ActorPropDraw(prop: prop)
            draw.prop = prop
            return draw
        }
        streamer.doorState.actorProps[actor] = after.isEmpty ? nil : after
        if let skeleton {
            for prop in props where !before.contains(where: { $0.prop.isSameObject(as: prop) }) {
                streamer.runner.enqueueActorProp(ActorPropRequest(
                    actor: actor, prop: prop, skeletonPath: skeleton
                ))
            }
        }
        for draw in before where !after.contains(where: { $0.prop.isSameObject(as: draw.prop) }) {
            streamer.coverage.evictUnused(draw.assets)
        }
        if Self.isPlayer(actor) {
            publishPlayerProps()
        } else if before.contains(where: \.isDrawn) || after.contains(where: \.isDrawn) {
            streamer.sink(viewScene(), nil)
        }
    }

    private static func isPlayer(_ actor: FormID) -> Bool {
        actor.rawValue == PlayerBody.referenceFormID
    }

    /// The renderer holds the player's body, so its objects go there and not into a scene.
    private func publishPlayerProps() {
        let draws = streamer.doorState.actorProps[FormID(PlayerBody.referenceFormID)] ?? []
        let shown = draws.filter(\.isDrawn)
        streamer.events.onPlayerPropsChanged?(PlayerHeldModels(
            body: shown.filter { !$0.isOnArms }.compactMap(\.model),
            arms: shown.filter(\.isOnArms).compactMap(\.model),
            locksView: draws.contains { $0.model != nil }
        ))
    }

    /// The skeleton of the view in use.
    private var playerSkeletonPath: String {
        streamer.events.isFirstPersonView?() == true
            ? PlayerBehaviorGraph.firstPersonRigPath : ActorClipLoader.playerSkeletonPath
    }

    /// Hangs a loaded model on the player. The view in use now picks the skeleton, so a model
    /// fitted to the other one loads again.
    private func hangOnPlayer(_ model: RenderModel, entry: ActorPropLoadResult, at index: Int) {
        let request = entry.request
        guard request.skeletonPath == playerSkeletonPath else {
            streamer.runner.enqueueActorProp(ActorPropRequest(
                actor: request.actor, prop: request.prop, skeletonPath: playerSkeletonPath
            ))
            return
        }
        streamer.doorState.actorProps[request.actor]?[index].model = model
        streamer.doorState.actorProps[request.actor]?[index].assets = entry.assets
        streamer.doorState.actorProps[request.actor]?[index].isOnArms =
            request.skeletonPath == PlayerBehaviorGraph.firstPersonRigPath
        publishPlayerProps()
    }

    /// Takes loaded prop models. Returns true when one became drawable.
    public func integrateActorProps() -> Bool {
        var changed = false
        for entry in streamer.runner.drainCompletedActorProps() {
            let actor = entry.request.actor
            // A prop replaced or removed while it loaded is dropped.
            let index = streamer.doorState.actorProps[actor]?
                .firstIndex { $0.prop.isSameObject(as: entry.request.prop) }
            guard let index else {
                streamer.coverage.evictUnused(entry.assets)
                continue
            }
            switch entry.result {
            case let .success(model) where Self.isPlayer(actor):
                hangOnPlayer(model, entry: entry, at: index)
            case let .success(model):
                streamer.doorState.actorProps[actor]?[index].model = model
                streamer.doorState.actorProps[actor]?[index].assets = entry.assets
                changed = true
            case let .failure(error):
                streamer.doorState.actorProps[actor]?.remove(at: index)
                streamer.coverage.evictUnused(entry.assets)
                let path = entry.request.prop.modelPath
                CellStreamer.logger.warning(
                    """
                    [WARNING] idle prop \(path, privacy: .public) on \
                    \(actor.description, privacy: .public) did not load: \
                    \(String(describing: error), privacy: .public)
                    """
                )
            }
        }
        return changed
    }

    /// What the sink draws: the interior, or the resident exterior cells, plus
    /// every loaded prop whose actor is in it.
    public func viewScene() -> RenderScene {
        if let map = streamer.mapLOD.scene {
            return map.renderScene
        }
        let base = streamer.interiorScene?.renderScene ?? streamer.composition.composedScene()
        let props = streamer.doorState.actorProps.sorted { $0.key.rawValue < $1.key.rawValue }
            .flatMap { actor, draws -> [RenderScene] in
                guard let playback = base.actorPlayback(for: actor) else { return [] }
                return draws.filter(\.isDrawn).compactMap(\.model)
                    .map { .actorProp($0, on: playback) }
            }
        return props.isEmpty ? base : RenderScene(merging: [base] + props)
    }

    private func residentActorPlayback(for actor: FormID) -> ActorAnimationPlayback? {
        let scenes = streamer.interiorScene.map { [$0] } ?? Array(streamer.composition.cells.values)
        return scenes.lazy.compactMap { $0.renderScene.actorPlayback(for: actor) }.first
    }
}

extension CellStreamer.PropSteps {
    /// Drops the props of actors no loaded cell holds and returns their assets. The
    /// idle's own end cannot remove them, because it finds no reference by then.
    func takeDepartedActorProps() -> CellAssets {
        let scenes = (streamer.interiorScene.map { [$0] } ?? []) +
            Array(streamer.composition.cells.values)
        var departed = CellAssets()
        for (actor, draws) in streamer.doorState.actorProps
            where !Self.isPlayer(actor)
            && !scenes.contains(where: { $0.renderScene.actorPlayback(for: actor) != nil })
        {
            streamer.doorState.actorProps.removeValue(forKey: actor)
            for draw in draws {
                departed.meshKeys.formUnion(draw.assets.meshKeys)
                departed.textureKeys.formUnion(draw.assets.textureKeys)
            }
        }
        return departed
    }

    /// The keys of every prop that stays, so eviction keeps them.
    var actorPropAssets: CellAssets {
        streamer.doorState.actorProps.values.joined().reduce(into: CellAssets()) { assets, draw in
            assets.meshKeys.formUnion(draw.assets.meshKeys)
            assets.textureKeys.formUnion(draw.assets.textureKeys)
        }
    }
}
