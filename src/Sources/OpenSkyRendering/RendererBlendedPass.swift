// Shapes with a blending alpha property: stream water, foam, waterfalls, beards, brows.
// They draw after the cell water plane, farthest group first, and read depth
// without writing it, so a surface behind another one still shows through.

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import simd

extension Renderer {
    func encodeBlendedGroups(state: inout ScenePassState) {
        state.cullList = .alphaTested
        encodeBlendedShapes(
            of: frameDrawGroups.alphaTested, eye: frameInput.view.position,
            skyFades: frameInput.instancePoses.skyStaticFades, state: &state
        )
        state.cullList = nil
    }

    /// The blended shapes among `groups`, farthest from `eye` first.
    func encodeBlendedShapes(
        of groups: [DrawGroup], eye: SIMD3<Float>, skyFades: [UInt32: Float] = [:],
        state: inout ScenePassState
    ) {
        let order = Self.blendedDrawOrder(groups, eye: eye, skyFades: skyFades)
        guard !order.isEmpty else { return }
        let debug = isRenderDebugActive ? debugPipelines : nil
        let pipelines = GroupPipelines(
            staticMesh: blendedPipeline, skinned: skinnedBlendedPipelines.skinned,
            morphedSkinned: skinnedBlendedPipelines.morphed
        ).resolved(debug: debug)
        let additive = GroupPipelines(
            staticMesh: additivePipelines.staticMesh, skinned: additivePipelines.skinned,
            morphedSkinned: additivePipelines.morphed
        ).resolved(debug: debug)
        let layers = effectiveRenderLayers
        state.materialDepth = .readOnly
        state.isBlendedPass = true
        state.encoder.setDepthStencilState(waterDepthState)
        state.encoder.setStencilReferenceValue(MaterialDepthStates.stencilReference)
        var boundPipeline: ObjectIdentifier?
        state.boundTextures = BoundTextures()
        for index in order where layers.contains(groups[index].layer) {
            let group = groups[index]
            encode(
                (group, index),
                pipelines: group.material.additiveBlend == nil ? pipelines : additive,
                boundPipeline: &boundPipeline, state: &state
            )
        }
        state.isBlendedPass = false
        endMaterialDrawState(state: &state)
    }

    /// Indices of the blended groups, farthest first, so a nearer surface blends
    /// over a farther one. The instances inside one group are not sorted.
    nonisolated static func blendedDrawOrder(
        _ groups: [DrawGroup], eye: SIMD3<Float>, skyFades: [UInt32: Float] = [:]
    ) -> [Int] {
        groups.indices
            .filter { groups[$0].drawsBlended(skyFades: skyFades) }
            .map { (index: $0, distance: simd_distance_squared(groups[$0].lightingCenter, eye)) }
            .sorted { $0.distance != $1.distance ? $0.distance > $1.distance : $0.index < $1.index }
            .map(\.index)
    }
}
