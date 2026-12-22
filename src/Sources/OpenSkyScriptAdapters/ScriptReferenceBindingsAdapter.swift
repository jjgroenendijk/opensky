import Foundation
import MetalKit
import OpenSkyActorPresentation
import OpenSkyAgentControl
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyRuntimeState
import OpenSkyScripting
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `ScriptReferenceBindingsAdapter` reads from the session.
@MainActor
public protocol ScriptReferenceBindingsHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var combatWorld: any CombatWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `ScriptWorldAdapter`, over its own narrow host.
public struct ScriptReferenceBindingsAdapter {
    public let game: any ScriptReferenceBindingsHost
    let nodeBindings: ScriptNodeBindingsAdapter
}

extension ScriptReferenceBindingsAdapter {
    /// Where `PlayImpactEffect`'s pick meets a surface. A node not readable now picks
    /// from the reference. "Local" rotation is the node's turn inside its parent node.
    func impactHit(of pick: PapyrusImpactPick) -> ImpactPickHit? {
        let streamer = game.streamer
        let isPlayer = pick.source.namingPlayer == .player
        guard
            let place = isPlayer
            ? game.gameSession?.walkController.feetPosition
            : game.scripts.bridge?.referenceState(for: pick.source)?.transform.position
        else { return nil }
        let node = pick.node.isEmpty ? nil : isPlayer
            ? playerNode(named: pick.node)
            : nodeBindings.readyNode(of: pick.source, named: pick.node)
        let origin = node.map { simd_make_float3($0.world.columns.3) } ?? place
        var direction = pick.direction
        if let node, pick.appliesNodeRotation {
            let turn = pick.usesNodeLocalRotation ? node.local : node.world
            let turned = turn * SIMD4(direction, 0)
            direction = SIMD3(turned.x, turned.y, turned.z)
        }
        let query = ShapeSweepQuery.sphere(
            center: origin, radius: 1, direction: direction, maximumDistance: pick.length
        )
        let solid = game.combatWorld.sweep(query).map {
            (
                distance: $0.distance,
                hit: ImpactPickHit(position: $0.position, material: $0.material, normal: $0.normal)
            )
        }
        return ImpactPick.resolve(
            along: (origin, direction), length: pick.length, staticHit: solid
        ) { point in
            streamer.collision.sampleTerrain(at: point).flatMap { sample in
                sample.isCeiling(over: origin.z) ? nil : ImpactPickGround(
                    height: sample.height, material: sample.material, normal: sample.normal
                )
            }
        }
    }

    /// The player's body is not a placed reference: its own rig holds its place and pose.
    private func playerNode(named name: String) -> (local: simd_float4x4, world: simd_float4x4)? {
        guard
            let session = game.gameSession, let body = session.playerBody,
            let bones = session.playerAnimation?.animatedBonesByName
        else { return nil }
        let names = body.animation.skeleton.boneNames
        guard
            let index = names
                .firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }),
            let model = bones[names[index]]
        else { return nil }
        let parents = body.animation.skeleton.parentIndices
        let parent = parents.indices.contains(index) ? parents[index] : -1
        let parentModel = names.indices.contains(parent) ? bones[names[parent]] : nil
        return (parentModel.map { $0.inverse * model } ?? model, body.transform * model)
    }
}
