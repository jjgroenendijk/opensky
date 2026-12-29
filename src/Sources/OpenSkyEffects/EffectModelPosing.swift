// The port through which a higher layer poses effect models: a model whose nodes move,
// by its own controllers or by its effect graph, draws as its own posed copy.
// See docs/opensky/rendering/visual-effects.md#posed-effect-models.

public import OpenSkyFormatsCore
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyWorldInterface
public import simd

/// One effect drawn as its own copy, posed by `animation` each frame.
nonisolated public struct PosedEffectModel: Sendable {
    public let model: RenderModel
    public let animation: any RenderAnimation
    /// Each moved node's change from its rest in the model frame, by lowercased name, so
    /// the particle systems below it move with it.
    public let nodeDeltas: [String: float4x4]

    public init(
        model: RenderModel, animation: any RenderAnimation, nodeDeltas: [String: float4x4] = [:]
    ) {
        self.model = model
        self.animation = animation
        self.nodeDeltas = nodeDeltas
    }
}

/// Where the behaviour graph of an effect's art stands.
nonisolated public enum EffectGraphStatus: Equatable, Sendable {
    /// The model names no graph, or graphs are off.
    case noGraph
    case loading
    /// `ended` once the graph gave the `EndAnim` event.
    case running(ended: Bool)
}

@MainActor
public protocol EffectModelPosing: AnyObject {
    /// Steps the models that move and returns their copies by instance id. A model left
    /// out draws the shared copy. An id missing from `models` has ended.
    func pose(_ models: [VisualEffectModel], deltaTime: Float) -> [Int: PosedEffectModel]
    /// The NIF sequences the effect's graph plays now; empty without a graph or a sequence.
    func playedSequences(ofEffect id: Int) -> [PlayedSequence]
    /// How far the graph of the effect, which draws `model`, is.
    func graphStatus(ofEffect id: Int, model: String) -> EffectGraphStatus
    /// Sends an event to the effect's graph; false when no graph takes it.
    func raise(_ event: String, onEffect id: Int) -> Bool
    /// Whether the effect's graph has sent `event` since it started.
    func hasSent(_ event: String, fromEffect id: Int) -> Bool
    /// Moves the effect's graph on by `seconds` once it runs.
    func skip(_ seconds: Float, onEffect id: Int)
    /// How far the load of an explosion's model is, with its times. The first call starts it.
    func explosionModelState(_ path: String) -> ExplosionModelState
}

extension EffectModelPosing {
    public func skip(_: Float, onEffect _: Int) {}

    public func hasSent(_: String, fromEffect _: Int) -> Bool {
        false
    }
}
