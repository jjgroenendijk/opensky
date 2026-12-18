import Foundation
import MetalKit
import OpenSkyActorPresentation
import OpenSkyAgentControl
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyEffects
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
        guard
            let state = game.scripts.bridge?.referenceState(for: pick.source)
        else { return nil }
        let node = pick.node.isEmpty ? nil : nodeBindings.readyNode(
            of: pick.source,
            named: pick.node
        )
        let origin = node.map { simd_make_float3($0.world.columns.3) }
            ?? state.transform.position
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
            streamer.collision.sampleTerrain(at: point).map { sample in
                ImpactPickGround(
                    height: sample.height, material: sample.material, normal: sample.normal
                )
            }
        }
    }
}
