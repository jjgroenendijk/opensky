// Runtime GRAS visibility + instanced draw encoding. Scene build owns model
// loading/grouping; each frame applies user density/distance, frustum culling,
// then a hard upload budget before one indexed draw per surviving group.

import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// The frame's density and distance limits, and the instances the budget has left.
    private struct GrassInstanceFilter {
        let density: Float
        let drawDistance: Float
        var remaining: Int

        var maximumDistanceSquared: Float {
            drawDistance * drawDistance
        }
    }

    func encodeGrass(groups: [GrassDrawGroup], state: inout ScenePassState) {
        var stats = GrassDrawStats(
            sceneInstances: groups.reduce(0) { $0 + $1.instances.count }
        )
        let density = simd_clamp(grassDensityScale, 0, 1)
        let distance = simd_clamp(
            grassDrawDistance,
            GrassRenderPolicy.minimumDrawDistance,
            GrassRenderPolicy.maximumDrawDistance
        )
        // The grass enable is the feature switch and the layer mask is the view
        // filter; `effectiveRenderLayers` has already ANDed the two, so testing
        // the layer alone here would double-count the enable.
        guard effectiveRenderLayers.contains(.grass), density > 0, !groups.isEmpty else {
            stats.densityCulledInstances = stats.sceneInstances
            lastGrassDrawStats = stats
            return
        }

        var filter = GrassInstanceFilter(
            density: density,
            drawDistance: distance,
            remaining: min(max(grassInstanceBudget, 0), GrassRenderPolicy.maximumInstancesPerFrame)
        )
        beginMeshGrassFrame(slot: state.slot, groupCount: groups.count)
        grassNearLists.beginFrame(groupCount: groups.count)
        for (index, group) in groups.enumerated() {
            encodeGrassGroup(
                (group, index),
                filter: &filter,
                state: &state,
                stats: &stats
            )
        }
        lastGrassDrawStats = stats
    }

    private func writeGrassInstances(
        _ entry: (group: GrassDrawGroup, index: Int),
        filter: inout GrassInstanceFilter,
        state: inout ScenePassState,
        stats: inout GrassDrawStats
    ) -> (written: Int, base: Int) {
        let base = state.slot * instanceSlotCapacity + state.instanceCursor
        let stride = MemoryLayout<InstanceTransform>.stride
        var written = 0
        let near = grassNearLists.list(
            of: entry.group.instances, mesh: ObjectIdentifier(entry.group.mesh),
            index: entry.index,
            reach: GrassNearLists.Reach(
                viewer: frameInput.view.position, density: filter.density,
                drawDistance: filter.drawDistance
            )
        )
        stats.densityCulledInstances += near.densityCulled
        stats.distanceCulledInstances += near.outside
        for index in near.indices {
            let instance = entry.group.instances[Int(index)]
            let delta = instance.position - frameInput.view.position
            guard simd_length_squared(delta) <= filter.maximumDistanceSquared else {
                stats.distanceCulledInstances += 1
                continue
            }
            if let bounds = instance.bounds, !state.frustum.intersects(bounds) {
                stats.frustumCulledInstances += 1
                state.stats.culledInstances += 1
                continue
            }
            guard filter.remaining > 0 else {
                stats.budgetDroppedInstances += 1
                continue
            }
            writeGrassTransform(instance, at: base + written, stride: stride)
            written += 1
            filter.remaining -= 1
        }
        return (written, base)
    }

    private func encodeGrassGroup(
        _ entry: (group: GrassDrawGroup, index: Int),
        filter: inout GrassInstanceFilter,
        state: inout ScenePassState,
        stats: inout GrassDrawStats
    ) {
        let (group, index) = entry
        let upload = writeGrassInstances(
            entry, filter: &filter, state: &state, stats: &stats
        )
        guard upload.written > 0 else { return }
        state.instanceCursor += upload.written
        let uniformOffset = writeGrassUniforms(
            group: group,
            slot: state.slot,
            draw: state.drawCursor
        )
        state.drawCursor += 1
        stats.drawCalls += 1
        stats.drawnInstances += upload.written
        state.stats.drawCalls += 1
        state.stats.drawnInstances += upload.written
        state.encoder.setCullMode(group.material.doubleSided ? .none : .back)
        argumentTable.setAddress(
            group.mesh.vertexBuffer.gpuAddress,
            index: BufferIndex.vertices.rawValue
        )
        argumentTable.setAddress(
            drawUniformBuffer.gpuAddress + UInt64(uniformOffset),
            index: BufferIndex.drawUniforms.rawValue
        )
        let stride = MemoryLayout<InstanceTransform>.stride
        argumentTable.setAddress(
            instanceTransformBuffer.gpuAddress + UInt64(upload.base * stride),
            index: BufferIndex.instanceTransforms.rawValue
        )
        argumentTable.setTexture(
            streamedBinding(group.material.diffuse),
            index: TextureIndex.diffuse.rawValue
        )
        recordGrassMotion(
            group, uniformOffset: uniformOffset, base: upload.base, count: upload.written
        )
        if
            encodeMeshGrassGroup(
                group, instanceCount: upload.written, groupIndex: index, state: state
            )
        {
            return
        }
        state.encoder.setRenderPipelineState(
            isRenderDebugActive ? debugPipelines.grass : grassPipeline
        )
        state.encoder.drawIndexedPrimitives(
            primitiveType: .triangle,
            indexCount: group.mesh.indexCount,
            indexType: .uint16,
            indexBuffer: group.mesh.indexBuffer.gpuAddress,
            indexBufferLength: group.mesh.indexBuffer.length,
            instanceCount: upload.written
        )
    }

    private func writeGrassTransform(
        _ instance: GrassDrawInstance,
        at index: Int,
        stride: Int
    ) {
        var transform = InstanceTransform(
            modelMatrix: instance.modelMatrix,
            normalMatrix: instance.normalMatrix,
            instanceColor: SIMD4(instance.color, 1),
            grassParameters: SIMD4(instance.wavePeriod, instance.phase, 0, 0),
            surfaceFade: .zero
        )
        unsafe instanceTransformBuffer.contents()
            .advanced(by: index * stride)
            .copyMemory(from: &transform, byteCount: MemoryLayout<InstanceTransform>.size)
    }

    private func writeGrassUniforms(
        group: GrassDrawGroup,
        slot: Int,
        draw: Int
    ) -> Int {
        let offset = Self.alignedDrawUniformsSize * (slot * drawUniformSlotCapacity + draw)
        let height = group.mesh.localBounds.max.z - group.mesh.localBounds.min.z
        var uniforms = GrassDrawUniforms(
            uvOffset: group.material.uvOffset,
            uvScale: group.material.uvScale,
            materialAlpha: group.material.alpha,
            alphaThreshold: group.material.alphaTestThreshold ?? 0.5,
            modelMinimumZ: group.mesh.localBounds.min.z,
            inverseModelHeight: height > .ulpOfOne ? 1 / height : 0,
            receivesShadows: 1
        )
        unsafe drawUniformBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<GrassDrawUniforms>.size)
        return offset
    }
}

extension Renderer {
    /// Grass near lists built in the last frame.
    public var grassNearListRebuilds: Int {
        grassNearLists.rebuiltLastFrame
    }
}
