// The carried lights in the actors' hands: each one's model on the hand and its light at the
// flame (docs/skyrim/formats/lighting.md#a-light-in-a-hand).

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `EffectsHeldLightsAdapter` reads from the session.
@MainActor
public protocol EffectsHeldLightsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var effects: any EffectsPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var renderer: (any RendererPort)? { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `EffectsWorldAdapter`, over its own narrow host.
struct EffectsHeldLightsAdapter {
    let game: any EffectsHeldLightsHost
    let placement: EffectsEffectPlacementAdapter

    /// Above the instance ids of the projectiles and the beams, so each held light keeps its
    /// own particles.
    static let instanceBase: UInt32 = 1 << 31
    private static let smallestRadius: Float = 0.1
    private static let flattestFalloff: Float = 0.01

    /// The player's light, which is the one of the body in view, then the NPCs'.
    func heldLights() -> [HeldLight] {
        let swims = game.gameSession?.walkController.isSwimming == true
        let player = swims
            ? nil : heldLight(of: .player, reference: PlayerBody.referenceFormID)
        let others = game.actorWorld.combatActors().compactMap { actor -> HeldLight? in
            guard
                actor.key != .player, actor.isSwimming != true,
                let entry = game.streamer.referenceEntry(key: actor.key)
            else { return nil }
            return heldLight(of: actor.key, reference: entry.formID.rawValue)
        }
        return [player].compactMap(\.self) + others
    }

    private func heldLight(of holder: ReferenceKey, reference: UInt32) -> HeldLight? {
        guard
            let item = game.inventory.itemConditions.heldLight(of: holder),
            let record = game.effects.records.lights
                .resolve(item, fromPlugin: FormIDResolver.loadOrderSpaceName)?.record,
            let path = record.details.model?.path,
            let nodes = game.effects.lightNodes(ofModel: path),
            let hand = hand(of: holder, bone: nodes.parentBone)
        else { return nil }
        var model = VisualEffectModel(
            path: path, transform: hand,
            instanceID: Int(Self.instanceBase | (reference & ~Self.instanceBase))
        )
        model.fadeOut = game.renderer?.actorCameraFadeOuts[reference] ?? 0
        return HeldLight(
            holder: holder, model: model,
            light: light(of: record, at: hand * nodes.light, holder: holder, reference: reference)
        )
    }

    /// The posed skeleton node `bone`, in any case, or the actor's root for a model that names
    /// none. Nil for an actor without a pose.
    private func hand(of holder: ReferenceKey, bone: String?) -> float4x4? {
        guard let bone else { return placement.effectTransform(of: holder) }
        return placement.effectBones(of: holder)
            .first { $0.key.caseInsensitiveCompare(bone) == .orderedSame }?.value
    }

    /// The radius and the fade come from the record alone. Only the player's light flickers.
    private func light(
        of record: LightRecord, at node: float4x4, holder: ReferenceKey, reference: UInt32
    ) -> RenderPointLight {
        var animation = holder == .player
            ? RenderLightAnimation(light: record, reference: reference) : nil
        animation?.placement = node
        return RenderPointLight(
            position: SIMD3(node.columns.3.x, node.columns.3.y, node.columns.3.z),
            radius: record.radius > 0 ? Float(record.radius) : Self.smallestRadius,
            color: record.addedColor * max(0, record.fade),
            falloffExponent: max(Self.flattestFalloff, record.falloffExponent),
            animation: animation, castsShadows: record.castsShadows
        )
    }
}
