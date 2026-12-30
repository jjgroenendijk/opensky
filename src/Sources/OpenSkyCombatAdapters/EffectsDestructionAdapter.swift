// What a destruction stage does in the world: it swaps the model, keeps damaging the
// object each second, and for each stage passed throws debris and sets off the
// explosion. See docs/skyrim/scripting/papyrus-destruction.md#in-the-game.

import Foundation
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `EffectsDestructionAdapter` reads from the session.
@MainActor
public protocol EffectsDestructionHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var effects: any EffectsPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// The objects a stage left burning, and the time toward their next tick.
public struct DestructionBurns {
    /// The changes not applied yet, oldest first: an explosion waits for the object's model.
    var waiting: [DestructionStageChange] = []
    /// Damage per second for each object a stage keeps damaging.
    public var perSecond: [ReferenceKey: Float] = [:]
    /// The objects that may explode soon.
    var dangers: [ReferenceKey: ObjectDanger] = [:]
    var clock: Float = 0
    /// Moves each stage explosion inside its object's bounds.
    let random = RandomStream(seed: StageBlastPlacement.seed)

    public init() {}
}

/// Part of `EffectsWorldAdapter`, over its own narrow host.
public struct EffectsDestructionAdapter {
    public let game: any EffectsDestructionHost

    public init(game: any EffectsDestructionHost) {
        self.game = game
    }

    /// Applies the stages the last hits passed, then a second of damage over time.
    public func step(_ seconds: Float, burns: inout DestructionBurns) {
        guard let bridge = game.scripts.bridge else { return }
        burns.waiting += bridge.takeDestructionChanges()
        while let change = burns.waiting.first, let model = oldModel(for: change) {
            burns.waiting.removeFirst()
            apply(change, oldModel: model, through: bridge, burns: &burns)
        }
        noteDangers(seconds, through: bridge, burns: &burns)
        burn(seconds, through: bridge, burns: &burns)
    }

    private func noteDangers(
        _ seconds: Float, through bridge: some PapyrusWorldStateBridgePort,
        burns: inout DestructionBurns
    ) {
        burns.advanceDangers(seconds)
        for outlook in bridge.takeDestructionOutlooks() {
            burns.dangers[outlook.reference] = ObjectDangerRule.danger(
                in: outlook, explosion: game.combat.explosions.spec(for:)
            )
        }
    }

    private func burn(
        _ seconds: Float, through bridge: some PapyrusWorldStateBridgePort,
        burns: inout DestructionBurns
    ) {
        guard !burns.perSecond.isEmpty else { return }
        burns.clock += seconds.isFinite ? max(seconds, 0) : 0
        while burns.clock >= 1 {
            burns.clock -= 1
            for (key, damage) in burns.perSecond.sorted(by: { $0.key < $1.key }) {
                let stillBurns = bridge.destructionHealthLeft(of: key).map { $0 > 0 } ?? false
                guard stillBurns else {
                    burns.perSecond[key] = nil
                    continue
                }
                bridge.damageDestructible(key, amount: damage, forced: true)
            }
        }
    }

    /// What an explosion needs of the model the object shows before the change. Nil while that
    /// model loads.
    private func oldModel(for change: DestructionStageChange) -> ExplosionModelTiming? {
        let key = change.reference
        guard
            change.stages.contains(where: { $0.explosion != nil }),
            let path = game.worldState.component(ReferenceDamageModel.self, for: key)?.path
            ?? game.streamer.placedRecords?.baseModelPath(for: key)
        else { return ExplosionModelTiming() }
        switch game.effects.explosionModelState(path) {
        case .loading: return nil
        case .failed: return ExplosionModelTiming()
        case let .loaded(model): return model
        }
    }

    private func apply(
        _ change: DestructionStageChange,
        oldModel: ExplosionModelTiming,
        through bridge: some PapyrusWorldStateBridgePort,
        burns: inout DestructionBurns
    ) {
        let key = change.reference
        if let last = change.stages.last {
            showLast(last, of: change)
            burns.perSecond[key] = last.selfDamagePerSecond > 0 ? last.selfDamagePerSecond : nil
        }
        guard let transform = bridge.referenceState(for: key)?.transform else { return }
        let explosions = game.combat.explosions
        for stage in change.stages {
            if let debris = stage.debris, stage.debrisCount > 0 {
                explosions.throwDebris(
                    debris, at: transform.position, scale: transform.scale,
                    count: stage.debrisCount
                )
            }
            guard let blast = stage.explosion.flatMap(explosions.spec(for:)) else { continue }
            let cause = bridge.actorCause(of: key)
            for place in places(of: change, in: oldModel, at: transform, burns: burns) {
                let at = place.columns.3
                let turn = MatrixMath.eulerAngles(of: MatrixMath.orientation(of: place))
                explosions.detonate(
                    blast, at: SIMD3(at.x, at.y, at.z), cause: .script,
                    origin: ExplosionOrigin(rotation: turn, cause: cause)
                )
            }
        }
    }

    /// A stage with its own model swaps to it; otherwise the mesh shows the stage.
    private func showLast(_ last: DestructionStageChange.Stage, of change: DestructionStageChange) {
        let key = change.reference
        let model = change.stages.last(where: { $0.model != nil })?.model
            ?? game.worldState.component(ReferenceDamageModel.self, for: key)?.path
        game.worldState.set(
            ReferenceDamageModel(
                path: model, stage: last.model == nil ? change.modelDamageStage : nil
            ),
            for: key
        )
    }

    /// Each active blast node gives one explosion with the node's place and turn. Without one
    /// there is one near the middle of the object, with the object's rotation.
    private func places(
        of change: DestructionStageChange, in model: ExplosionModelTiming,
        at transform: ReferenceTransformOverride, burns: DestructionBurns
    ) -> [float4x4] {
        let toWorld = MatrixMath.placement(
            position: transform.position, rotation: transform.rotation, scale: transform.scale
        )
        let active = model.markers.filter { $0.isActive(atStage: change.modelDamageStage) }
        guard active.isEmpty else { return active.map { toWorld * $0.transform } }
        let bound = model.bound
            ?? BoundingSphere(center: change.boundsCentre, radius: change.boundRadius)
        let centre = StageBlastPlacement.position(
            in: bound.transformed(by: toWorld), random: { burns.random.float(in: 0 ..< 1) }
        )
        return [MatrixMath.placement(position: centre, rotation: transform.rotation, scale: 1)]
    }
}
