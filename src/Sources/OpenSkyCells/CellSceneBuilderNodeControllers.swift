// Placed meshes with free-running node controllers or billboards in a cell build: a
// reference that no object graph or door sequence animates, whose mesh has an active
// controller, or a billboard the vertex shader cannot turn, draws its own node-skinned copy.
// See docs/skyrim/animation/object-animation.md#node-controllers.

import Foundation
import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyObjectAnimation
import OpenSkyRenderCore
import OpenSkyRendering

nonisolated extension CellSceneBuilder.CellAnimatedObjectBuilder {
    /// Block types that can move a node on its own clock or turn it to the camera. A mesh
    /// without one is not parsed.
    static let nodeControllerMarkers = [
        "NiTransformController", "BSLagBoneController", NIFBillboard.typeName
    ].map { Data($0.utf8) }
    /// A graph mesh's sequences are played by the graph's sequence generators.
    static let sequenceMarker = Data("NiControllerSequence".utf8)

    /// The rig of a mesh, read once per mesh. Nil for a mesh without a playing controller
    /// or a billboard that only the CPU can turn.
    /// A mesh that names a behaviour graph plays only its lag bones: its keyed controllers
    /// are a baked preview the graph replaces, such as the forge's 33-second smithing idle.
    func nodeControllerRig(modelPath: String) -> NodeControllerRig? {
        guard
            let fileSystem = owner.fileSystem,
            let key = attempt({ try owner.meshes.meshKey(for: modelPath) }) else { return nil }
        if let known = owner.caches.nodeControllerRigs[key] {
            return known
        }
        var rig: NodeControllerRig?
        let lagOnly = owner.meshes.extraData.behaviorProjectPath(forPath: modelPath) != nil
        if
            let data = attempt({ try fileSystem.contents(forPath: key) }),
            Self.nodeControllerMarkers.contains(where: { data.range(of: $0) != nil })
            || lagOnly && data.range(of: Self.sequenceMarker) != nil
        {
            rig = attempt { try NIFFile(data: data) }.flatMap { file in
                attempt { try NodeControllerRig(file: file, lagOnly: lagOnly) }.flatMap {
                    Self.turnsOnTheGPU($0, file: file) ? nil : $0
                }
            }
        }
        owner.caches.nodeControllerRigs[key] = .some(rig)
        return rig
    }

    /// The vertex shader turns the billboards of a rig that moves nothing else, so all
    /// references of the mesh share one GPU mesh.
    static func turnsOnTheGPU(_ rig: NodeControllerRig, file: NIFFile) -> Bool {
        guard
            rig.movesOnlyShaderBillboards(particleAncestors: []),
            let systems = attempt({ try file.particleSystems() }) else { return false }
        return rig.movesOnlyShaderBillboards(particleAncestors: systems.map(\.followedNodes))
    }

    /// Gives each instance whose mesh plays node controllers its own posed model and a playback.
    func animatedNodes(
        _ instances: inout [ResolvedInstance]
    ) -> [(mesh: CellNodeAnimation, playback: any RenderAnimation)] {
        var result: [(mesh: CellNodeAnimation, playback: any RenderAnimation)] = []
        for (index, instance) in instances.enumerated()
            where instance.animated == nil && !instance.isSequenceDoor
        {
            guard
                let rig = nodeControllerRig(modelPath: instance.modelPath),
                let copy = owner.objectBuilder.hazards.posedCopy(
                    of: instance,
                    skeleton: rig.skeleton
                )
            else { continue }
            instances[index] = copy.instance
            var mesh = CellNodeAnimation(
                reference: instance.formID, rig: rig, pose: copy.pose, placement: instance.transform
            )
            mesh.materials = copy.instance.model.sequenceDrive
            result.append((mesh, copy.playback))
        }
        return result
    }
}
