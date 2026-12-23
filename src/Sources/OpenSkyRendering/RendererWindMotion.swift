// Motion vectors for vertices the wind moves: tree sway, leaf flutter, and grass bend. The
// scene and grass passes record each such draw; the motion pass draws them again with this
// frame's and last frame's wind. Without it a leaf carries the camera's motion only, and the
// temporal path treats its new place as new detail. See docs/opensky/rendering/upscaling.md.

import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// One scene draw of a wind-moved group, kept for the motion pass.
struct WindMotionDraw {
    let group: DrawGroup
    let visible: VisibleInstances
    let uniformOffset: Int
    let alphaTested: Bool
}

/// One grass draw, kept for the motion pass.
struct GrassMotionDraw {
    let group: GrassDrawGroup
    let uniformOffset: Int
    let transforms: UInt64
    let count: Int
}

/// Last frame's wind, so a wind-moved vertex knows where it was.
struct WindMotionClock {
    var treeWind: SIMD4<Float>
    var grassWind: SIMD2<Float>
    var time: Float
}

extension Renderer {
    var currentWindClock: WindMotionClock {
        WindMotionClock(treeWind: frameTreeWind, grassWind: frameGrassWind, time: animationTime)
    }

    /// Keeps a scene draw whose vertices the wind moves. Moving groups get their own motion
    /// already, and a billboard turns with the camera, so both keep their present path. A
    /// skinned mesh counts only as a tree whose leaves or bones the wind moves.
    func recordWindMotion(
        _ group: DrawGroup, visible: VisibleInstances, uniformOffset: Int, state: ScenePassState
    ) {
        let motion = group.instances.first?.treeMotion
        let leaves = TreeMotion.uniform(
            motion, windWeighted: group.material.drawState.windWeighted
        ) != .zero
        let bones = TreeMotion.boneUniforms(
            motion, movingBones: group.mesh.movingTreeBones
        ) != .still
        guard
            upscale.collectsMotionDraws, upscale.objectMotionEnabled, let list = state.cullList,
            group.mesh.billboard == nil, !group.isMoving,
            group.mesh.isSkinned ? motion != nil && (leaves || bones) : leaves
        else { return }
        upscale.windMotionDraws.append(WindMotionDraw(
            group: group, visible: visible, uniformOffset: uniformOffset,
            alphaTested: list == .alphaTested
        ))
    }

    func recordGrassMotion(_ group: GrassDrawGroup, uniformOffset: Int, base: Int, count: Int) {
        guard upscale.collectsMotionDraws, upscale.objectMotionEnabled else { return }
        let stride = MemoryLayout<InstanceTransform>.stride
        upscale.grassMotionDraws.append(GrassMotionDraw(
            group: group, uniformOffset: uniformOffset,
            transforms: instanceTransformBuffer.gpuAddress + UInt64(base * stride), count: count
        ))
    }

    /// Draws the recorded wind-moved surfaces into the motion target. False when no encoder.
    func encodeWindMotion(
        _ frame: UpscaleFrame, sceneDepth: any MTLTexture, state: ScenePassState, uniforms: UInt64
    ) -> Bool {
        defer {
            upscale.windMotionDraws.removeAll(keepingCapacity: true)
            upscale.grassMotionDraws.removeAll(keepingCapacity: true)
        }
        guard !upscale.windMotionDraws.isEmpty || !upscale.grassMotionDraws.isEmpty else {
            return true
        }
        guard
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.objectMotionDescriptor(frame, sceneDepth: sceneDepth)
            )
        else { return false }
        encoder.label = "Wind Motion"
        encoder.barrier(
            afterQueueStages: Self.upscaleStages, beforeStages: [.vertex, .fragment],
            visibilityOptions: .device
        )
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment])
        encoder.setDepthStencilState(upscale.resources.motionDepthState)
        encoder.setFrontFacing(.counterClockwise)
        // The redraw repeats the scene's vertex maths in another shader, so its depth can land a
        // hair behind the scene's; the bias keeps those pixels.
        encoder.setDepthBias(-4, slopeScale: -1, clamp: 0)
        argumentTable.setAddress(uniforms, index: BufferIndex.motionUniforms.rawValue)
        encodeTreeMotion(ScenePassState(encoder: encoder, slot: state.slot, frustum: state.frustum))
        encodeGrassMotion(encoder)
        endMotionEncoder(encoder)
        return true
    }

    private func encodeTreeMotion(_ pass: ScenePassState) {
        let resources = upscale.resources
        for draw in upscale.windMotionDraws {
            let skinned = draw.group.mesh.isSkinned
            let pipeline = switch (skinned, draw.alphaTested) {
            case (false, false): resources.treeMotion
            case (false, true): resources.treeMotionAlphaTested
            case (true, false): resources.skinnedTreeMotion
            case (true, true): resources.skinnedTreeMotionAlphaTested
            }
            pass.encoder.setRenderPipelineState(pipeline)
            bindWindMotion(
                vertices: draw.group.mesh.vertexBuffer.gpuAddress,
                uniformOffset: draw.uniformOffset, diffuse: draw.group.material.diffuse
            )
            if skinned {
                bindSkinningBuffers(for: draw.group.mesh, slot: pass.slot)
            }
            argumentTable.setAddress(
                draw.visible.address, index: BufferIndex.instanceTransforms.rawValue
            )
            pass.encoder.setCullMode(draw.group.material.doubleSided ? .none : .back)
            drawVisible(draw.group.mesh, draw.visible, state: pass)
        }
    }

    private func encodeGrassMotion(_ encoder: any MTL4RenderCommandEncoder) {
        guard !upscale.grassMotionDraws.isEmpty else { return }
        encoder.setRenderPipelineState(upscale.resources.grassMotion)
        for draw in upscale.grassMotionDraws {
            let mesh = draw.group.mesh
            bindWindMotion(
                vertices: mesh.vertexBuffer.gpuAddress, uniformOffset: draw.uniformOffset,
                diffuse: draw.group.material.diffuse
            )
            argumentTable.setAddress(
                draw.transforms,
                index: BufferIndex.instanceTransforms.rawValue
            )
            encoder.setCullMode(draw.group.material.doubleSided ? .none : .back)
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle,
                indexCount: mesh.indexCount,
                indexType: .uint16,
                indexBuffer: mesh.indexBuffer.gpuAddress,
                indexBufferLength: mesh.indexBuffer.length,
                instanceCount: draw.count
            )
        }
    }

    private func bindWindMotion(vertices: UInt64, uniformOffset: Int, diffuse: any MTLTexture) {
        argumentTable.setAddress(vertices, index: BufferIndex.vertices.rawValue)
        argumentTable.setAddress(
            drawUniformBuffer.gpuAddress + UInt64(uniformOffset),
            index: BufferIndex.drawUniforms.rawValue
        )
        argumentTable.setTexture(streamedBinding(diffuse), index: TextureIndex.diffuse.rawValue)
    }
}
