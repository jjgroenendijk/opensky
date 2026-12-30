// The passes that draw the motion vectors. A fullscreen pass reprojects each pixel's
// depth with last frame's camera. A second pass redraws the moving groups (skinned
// meshes and references a body moves) with last frame's matrices and bones, where they
// are the visible surface. See docs/opensky/rendering/upscaling.md.

import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// True while the animation clock runs. In a pause, water and effects stand still, so
    /// they need no reactive mask and the hold may keep them like any still surface.
    var surfacesAnimate: Bool {
        motion.lastFrame == frameIndex - 1
            && motion.previousWindClock.map { $0.time != animationTime } ?? false
    }

    /// Writes this frame's motion uniforms and returns their GPU address.
    func writeMotionUniforms(_ frame: MotionFrame, slot: Int) -> UInt64 {
        let now = currentWindClock
        let before = frame.holdsLastFrame ? motion.previousWindClock ?? now : now
        var uniforms = UpscaleMotionUniforms(
            inverseJitteredViewProjection: frame.jitteredViewProjection.inverse,
            viewProjection: frame.viewProjection,
            previousViewProjection: frame.holdsLastFrame
                ? motion.previousViewProjection ?? frame.viewProjection : frame.viewProjection,
            nearDepthLimit: areFirstPersonArmsVisible ? FirstPersonCamera.depthSlice : 0,
            resetsHistory: frame.resetsHistory ? 1 : 0, surfacesAnimate: surfacesAnimate ? 1 : 0,
            padding2: 0,
            previousTreeWind: before.treeWind,
            previousGrassWind: before.grassWind,
            previousAnimationTime: before.time,
            padding3: 0
        )
        let buffer = upscale.resources.uniformBuffer
        let offset = UpscaleResources.uniformStride * slot
        unsafe buffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<UpscaleMotionUniforms>.size)
        return buffer.gpuAddress + UInt64(offset)
    }

    func encodeCameraMotion(_ frame: MotionFrame, sceneDepth: any MTLTexture, uniforms: UInt64)
        -> Bool
    {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = frame.target
        descriptor.colorAttachments[0].loadAction = .dontCare
        descriptor.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return false
        }
        encoder.label = "Camera Motion"
        encoder.barrier(
            afterQueueStages: .fragment, beforeStages: .fragment, visibilityOptions: .device
        )
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment])
        argumentTable.setAddress(uniforms, index: BufferIndex.motionUniforms.rawValue)
        argumentTable.setTexture(sceneDepth.gpuResourceID, index: TextureIndex.diffuse.rawValue)
        encoder.setRenderPipelineState(upscale.resources.cameraMotion)
        encoder.setCullMode(.none)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        endMotionEncoder(encoder)
        return true
    }

    /// Redraws the moving groups into the motion target. Their matrices this frame
    /// become next frame's previous ones. The arms draw into their own depth slice.
    func encodeObjectMotion(
        _ frame: MotionFrame,
        sceneDepth: any MTLTexture,
        slot: Int,
        groups lists: [[DrawGroup]],
        isArms: Bool = false
    ) -> Bool {
        let moving = movingGroups(lists, isArms: isArms)
        var count = 0
        for entry in moving {
            count += entry.placed.count
        }
        guard
            count > 0, let uniforms = motion.uniforms,
            let instances = motionInstanceRing(count: count, slot: slot)
        else { return true }
        guard
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.objectMotionDescriptor(frame, sceneDepth: sceneDepth)
            )
        else { return false }
        encoder.label = "Object Motion"
        encoder.barrier(
            afterQueueStages: .fragment, beforeStages: .fragment, visibilityOptions: .device
        )
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment])
        encoder.setDepthStencilState(upscale.resources.motionDepthState)
        encoder.setFrontFacing(.counterClockwise)
        argumentTable.setAddress(uniforms, index: BufferIndex.motionUniforms.rawValue)
        if isArms {
            setArmsViewport(on: encoder, target: frame.target)
            // Depths in the arms' thin slice lie so close together that the last bit of this
            // shader's result can lose to the scene shader's.
            encoder.setDepthBias(-16, slopeScale: -1, clamp: 0)
        }
        var cursor = 0
        for (group, placedInstances) in moving {
            let first = cursor
            for (index, placed) in placedInstances {
                let current = drawn(placed).modelMatrix
                let key = MotionKey(
                    mesh: ObjectIdentifier(group.mesh),
                    instance: placed.referenceFormID != 0 ? placed.referenceFormID : UInt32(index)
                )
                let previous = frame.holdsLastFrame
                    ? motion.previousModels[key] ?? current : current
                motion.models[key] = current
                instances.write(MotionInstance(current: current, previous: previous), at: cursor)
                cursor += 1
            }
            drawMotion(
                group,
                instances: (placedInstances.count, instances.address(at: first)),
                encoder: encoder,
                slot: slot
            )
        }
        endMotionEncoder(encoder)
        return true
    }

    /// The groups that move, each with the instances that show. A fading reference drops pixels
    /// in the scene pass; motion drawn over them would move the ground behind it, so it keeps
    /// the camera motion instead.
    private func movingGroups(
        _ lists: [[DrawGroup]], isArms: Bool
    ) -> [(group: DrawGroup, placed: [(offset: Int, element: DrawInstance)])] {
        guard motion.objectMotionEnabled else { return [] }
        var moving: [(group: DrawGroup, placed: [(offset: Int, element: DrawInstance)])] = []
        // Plain loops: a closure in main-actor code pays an executor check per call. A test by
        // index, because a loop variable would copy each group that does not move.
        for list in lists {
            for index in list.indices where isArms || list[index].isMoving {
                let group = list[index]
                var placed: [(offset: Int, element: DrawInstance)] = []
                for (offset, instance) in group.instances.enumerated()
                    where fadeOut(of: instance) == 0 && !bends(instance)
                {
                    placed.append((offset, instance))
                }
                if !placed.isEmpty { moving.append((group, placed)) }
            }
        }
        return moving
    }

    private func drawMotion(
        _ group: DrawGroup,
        instances run: (count: Int, address: UInt64),
        encoder: any MTL4RenderCommandEncoder,
        slot: Int
    ) {
        let (count, instances) = run
        let skinned = group.mesh.isSkinned
        let resources = upscale.resources
        if skinned, let morph = group.faceMorph {
            encoder.setRenderPipelineState(resources.morphedSkinnedMotion)
            bindFaceMorph(morph, slot: slot)
        } else {
            encoder.setRenderPipelineState(
                skinned ? resources.skinnedMotion : resources.staticMotion
            )
        }
        argumentTable.setAddress(
            group.mesh.vertexBuffer.gpuAddress, index: BufferIndex.vertices.rawValue
        )
        argumentTable.setAddress(instances, index: BufferIndex.motionInstances.rawValue)
        if skinned {
            bindMotionBones(group.mesh, slot: slot)
        }
        encoder.setCullMode(group.material.doubleSided ? .none : .back)
        encoder.drawInstances(
            of: group.mesh, .packed(count: count, address: instances)
        )
    }

    /// This frame's palette and last frame's. A mesh that was not drawn last frame has
    /// no palette there, so it uses this frame's and shows no skin motion.
    private func bindMotionBones(_ mesh: RenderMesh, slot: Int) {
        guard let skinning = mesh.skinningBuffer, let bones = mesh.boneMatrixBuffer else {
            return
        }
        prepareBoneMatricesOnce(for: mesh, slot: slot)
        let previousSlot = motion.previousBonePrepared.contains(ObjectIdentifier(mesh))
            ? (slot + GPUFactory.maxFramesInFlight - 1) % GPUFactory.maxFramesInFlight : slot
        argumentTable.setAddress(
            skinning.gpuAddress, index: BufferIndex.skinningAttributes.rawValue
        )
        argumentTable.setAddress(
            bones.gpuAddress + UInt64(mesh.boneMatrixOffset(slot: slot)),
            index: BufferIndex.boneMatrices.rawValue
        )
        argumentTable.setAddress(
            bones.gpuAddress + UInt64(mesh.boneMatrixOffset(slot: previousSlot)),
            index: BufferIndex.previousBoneMatrices.rawValue
        )
    }

    /// The last motion encoder hands its writes to the scaler's encoders.
    func endMotionEncoder(_ encoder: any MTL4RenderCommandEncoder) {
        encoder.barrier(
            afterStages: .fragment, beforeQueueStages: Self.upscaleStages,
            visibilityOptions: .device
        )
        encoder.endEncoding()
    }

    static func objectMotionDescriptor(
        _ frame: MotionFrame,
        sceneDepth: any MTLTexture
    ) -> MTL4RenderPassDescriptor {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = frame.target
        descriptor.colorAttachments[0].loadAction = .load
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.depthAttachment.texture = sceneDepth
        descriptor.depthAttachment.loadAction = .load
        descriptor.depthAttachment.storeAction = .store
        descriptor.stencilAttachment.texture = sceneDepth
        // The skin decals and the thin-feature hold read the stencil later.
        descriptor.stencilAttachment.loadAction = .load
        descriptor.stencilAttachment.storeAction = .store
        return descriptor
    }

    /// This slot's run of the motion instance ring, grown to fit `count`.
    private func motionInstanceRing(count: Int, slot: Int) -> MotionInstanceRun? {
        let first = motion.instanceCursor
        motion.instanceCursor += count
        if first + count > motion.instanceCapacity {
            let capacity = Self.slotCapacity(for: first + count)
            guard
                let buffer = attempt({
                    try GPUFactory.makeUniformBuffer(
                        device: device,
                        length: MemoryLayout<MotionInstance>.stride * capacity * GPUFactory
                            .maxFramesInFlight,
                        label: "MotionInstances"
                    )
                })
            else { return nil }
            if let old = motion.instances {
                retireAllocations([old])
            }
            motion.instances = buffer
            motion.instanceCapacity = capacity
            residencySet.addAllocation(buffer)
            residencySet.commit()
        }
        guard let buffer = motion.instances else { return nil }
        return MotionInstanceRun(buffer: buffer, base: slot * motion.instanceCapacity + first)
    }
}

/// One frame slot's part of the motion instance ring.
struct MotionInstanceRun {
    let buffer: any MTLBuffer
    let base: Int

    func write(_ instance: MotionInstance, at index: Int) {
        var value = instance
        unsafe buffer.contents().advanced(by: (base + index) * MemoryLayout<MotionInstance>.stride)
            .copyMemory(from: &value, byteCount: MemoryLayout<MotionInstance>.size)
    }

    func address(at index: Int) -> UInt64 {
        buffer.gpuAddress + UInt64((base + index) * MemoryLayout<MotionInstance>.stride)
    }
}

nonisolated extension DrawGroup {
    /// Skinned meshes animate and a body moves its references, so their pixels move
    /// apart from the camera.
    var isMoving: Bool {
        mesh.isSkinned || instances.contains { $0.referenceFormID != 0 }
    }
}
