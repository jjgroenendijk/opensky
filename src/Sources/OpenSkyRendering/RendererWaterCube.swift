// The cube map exterior water reflects when its worldspace names no cube map file, or the
// file is missing. Two faces refresh per frame
// (docs/skyrim/rendering/water.md#the-run-time-cube-map).

import Foundation
@preconcurrency @unsafe import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// The cube texture, its depth target, and one frame-uniform copy per face and frame slot.
final class WaterCubeCapture {
    let texture: any MTLTexture
    let depth: any MTLTexture
    let uniformBuffer: any MTLBuffer
    var schedule = WaterCubeSchedule()
    /// Every face has been drawn once, so the water may sample the cube.
    var filled = false
    /// The LOD draws' own uniform and transform rings, so they never share the scene
    /// pass's slots, whose cursors start again at 0.
    var rings: WaterCubeRings?
    var drawCursor = 0
    var instanceCursor = 0

    /// The game clears each face to the weather's sky-lower colour times this.
    static let clearScale: Float = 0.8333

    init(device: any MTLDevice, pixelFormat: MTLPixelFormat) throws {
        let colour = MTLTextureDescriptor.textureCubeDescriptor(
            pixelFormat: pixelFormat, size: WaterCubeFaces.size, mipmapped: false
        )
        colour.usage = [.renderTarget, .shaderRead]
        colour.storageMode = .private
        let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float_stencil8, width: WaterCubeFaces.size,
            height: WaterCubeFaces.size, mipmapped: false
        )
        depthDescriptor.usage = .renderTarget
        depthDescriptor.storageMode = .memoryless
        guard
            let texture = device.makeTexture(descriptor: colour),
            let depth = device.makeTexture(descriptor: depthDescriptor)
        else { throw RendererError.bufferAllocationFailed }
        texture.label = "WaterCube"
        depth.label = "WaterCubeDepth"
        self.texture = texture
        self.depth = depth
        uniformBuffer = try GPUFactory.makeUniformBuffer(
            device: device,
            length: Renderer.alignedFrameUniformsSize * GPUFactory.maxFramesInFlight
                * WaterCubeFaces.count,
            label: "WaterCubeFrameUniforms"
        )
    }
}

/// The draw-uniform, point-light, and instance rings of the cube's LOD draws.
struct WaterCubeRings {
    let draws: any MTLBuffer
    let pointLights: any MTLBuffer
    let instances: any MTLBuffer
    let drawCapacity: Int
    let instanceCapacity: Int

    var allocations: [any MTLAllocation] {
        [draws, pointLights, instances]
    }

    init(device: any MTLDevice, draws drawCount: Int, instances instanceCount: Int) throws {
        drawCapacity = Renderer.slotCapacity(for: max(drawCount, 1))
        instanceCapacity = Renderer.slotCapacity(for: max(instanceCount, 1))
        let frames = GPUFactory.maxFramesInFlight
        draws = try GPUFactory.makeUniformBuffer(
            device: device, length: Renderer.alignedDrawUniformsSize * drawCapacity * frames,
            label: "WaterCubeDrawUniforms"
        )
        pointLights = try GPUFactory.makeUniformBuffer(
            device: device,
            length: MemoryLayout<PointLightUniform>.stride
                * LightingConstant.maxPointLights.rawValue * drawCapacity * frames,
            label: "WaterCubePointLights"
        )
        instances = try GPUFactory.makeUniformBuffer(
            device: device,
            length: MemoryLayout<InstanceTransform>.stride * instanceCapacity * frames,
            label: "WaterCubeInstanceTransforms"
        )
    }
}

extension Renderer {
    /// Exterior water draws this frame with no cube map file of its own.
    private var drawsWaterWithoutCubeFile: Bool {
        guard
            waterCubeMapsEnabled, activeLighting == nil, drawsWeatherSky,
            effectiveRenderLayers.contains(.water), !isRenderDebugActive
        else { return false }
        return drawnWater.contains { waterCubeFile(for: $0) == nil }
    }

    func waterCubeFile(for item: WaterDrawItem) -> (any MTLTexture)? {
        item.environmentMap.flatMap { recordTextures?.texture($0) }
    }

    /// The run-time cube for water with no cube map file, once all its faces are drawn.
    var runtimeWaterCube: (any MTLTexture)? {
        guard activeLighting == nil, let cube = waterDepth.cube, cube.filled else { return nil }
        return cube.texture
    }

    /// The LOD land, object, and tree groups the cube holds.
    private var waterCubeGroups: (opaque: [DrawGroup], alphaTested: [DrawGroup]) {
        let layers = effectiveRenderLayers.intersection([.distantLOD, .treeLOD])
        let lod = { (group: DrawGroup) in layers.contains(group.layer) }
        return (
            frameDrawGroups.opaque.filter(lod),
            frameDrawGroups.alphaTested.filter {
                lod($0) && !$0.drawsBlended && !$0.drawsRefraction
            }
        )
    }

    /// Draws this frame's faces of the run-time cube before the scene pass reads it.
    /// `frameOffset` is the scene's frame uniforms, which each face copies.
    func encodeWaterCube(frameOffset: Int, slot: Int) {
        guard drawsWaterWithoutCubeFile, let capture = waterCubeCapture() else { return }
        let faces = capture.schedule.next(
            allFaces: frameInput.showsWorldMapSky || !capture.filled
        )
        let groups = waterCubeGroups
        let all = groups.opaque + groups.alphaTested
        guard
            let rings = waterCubeRings(
                capture, draws: all.count * faces.count,
                instances: all.reduce(0) { $0 + $1.instances.count } * faces.count
            )
        else { return }
        let main = unsafe frameUniformBuffer.contents().advanced(by: frameOffset)
            .load(as: FrameUniforms.self)
        let scene = (
            drawUniformBuffer, pointLightBuffer, instanceTransformBuffer,
            drawUniformSlotCapacity, instanceSlotCapacity
        )
        (drawUniformBuffer, pointLightBuffer, instanceTransformBuffer) =
            (rings.draws, rings.pointLights, rings.instances)
        (drawUniformSlotCapacity, instanceSlotCapacity) =
            (rings.drawCapacity, rings.instanceCapacity)
        defer {
            (drawUniformBuffer, pointLightBuffer, instanceTransformBuffer) =
                (scene.0, scene.1, scene.2)
            (drawUniformSlotCapacity, instanceSlotCapacity) = (scene.3, scene.4)
        }
        (capture.drawCursor, capture.instanceCursor) = (0, 0)
        for face in faces {
            guard let pass = beginWaterCubeFace(face, main: main, capture: capture, slot: slot)
            else { return }
            encodeWaterCubeContents(pass, groups: groups, capture: capture, slot: slot)
        }
        capture.filled = true
    }

    private func waterCubeCapture() -> WaterCubeCapture? {
        if let cube = waterDepth.cube { return cube }
        do {
            let capture = try WaterCubeCapture(device: device, pixelFormat: colorPixelFormat)
            residencySet.addAllocations([capture.texture, capture.uniformBuffer])
            residencySet.commit()
            waterDepth.cube = capture
            return capture
        } catch {
            waterCubeMapsEnabled = false
            return nil
        }
    }

    /// The cube's rings, regrown when this refresh needs more slots.
    private func waterCubeRings(
        _ capture: WaterCubeCapture, draws: Int, instances: Int
    ) -> WaterCubeRings? {
        if
            let rings = capture.rings, rings.drawCapacity >= draws,
            rings.instanceCapacity >= instances
        {
            return rings
        }
        do {
            let rings = try WaterCubeRings(device: device, draws: draws, instances: instances)
            residencySet.addAllocations(rings.allocations)
            residencySet.commit()
            if let old = capture.rings {
                retireAllocations(old.allocations)
            }
            capture.rings = rings
            return rings
        } catch {
            waterCubeMapsEnabled = false
            return nil
        }
    }

    /// Writes the face's frame uniforms and opens its pass, cleared to the game's colour.
    private func beginWaterCubeFace(
        _ face: Int, main: FrameUniforms, capture: WaterCubeCapture, slot: Int
    ) -> (encoder: any MTL4RenderCommandEncoder, frustum: Frustum)? {
        let basis = WaterCubeFaces.basis(face)
        let eye = frameInput.view.position
        let viewProjection = WaterCubeFaces.viewProjection(
            face: face, eye: eye, near: 1, far: Self.farPlane
        )
        var uniforms = main
        uniforms.viewProjectionMatrix = viewProjection
        uniforms.cameraPosition = eye
        uniforms.cameraForward = basis.forward
        uniforms.cameraRight = basis.right
        uniforms.cameraUp = basis.up
        // No sun and moon cards in the cube: the sky shader draws the sun disc itself.
        uniforms.weatherSkyEnabled = min(uniforms.weatherSkyEnabled, 1)
        uniforms.shadowsEnabled = 0
        uniforms.focusShadowCount = 0
        uniforms.screenSpaceReflections = 0
        let offset = Self.alignedFrameUniformsSize * (slot * WaterCubeFaces.count + face)
        unsafe capture.uniformBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<FrameUniforms>.size)
        let descriptor = Self.waterCubePass(
            face, capture: capture, skyLower: main.weatherSkyLowerColor
        )
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)
        else { return nil }
        bindScenePassFrameArguments(encoder: encoder, frameOffset: 0)
        encoder.label = "Water Cube Face \(face)"
        argumentTable.setAddress(
            capture.uniformBuffer.gpuAddress + UInt64(offset),
            index: BufferIndex.frameUniforms.rawValue
        )
        // The mirrored projection turns the triangles' winding around.
        encoder.setFrontFacing(.clockwise)
        return (encoder, Frustum(viewProjection: viewProjection))
    }

    private static func waterCubePass(
        _ face: Int, capture: WaterCubeCapture, skyLower: SIMD3<Float>
    ) -> MTL4RenderPassDescriptor {
        let lower = simd_max(skyLower * WaterCubeCapture.clearScale, .zero)
        let clear = SIMD3(powf(lower.x, 2.2), powf(lower.y, 2.2), powf(lower.z, 2.2))
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = capture.texture
        descriptor.colorAttachments[0].slice = face
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(clear.x), green: Double(clear.y), blue: Double(clear.z), alpha: 1
        )
        descriptor.depthAttachment.texture = capture.depth
        descriptor.depthAttachment.loadAction = .clear
        descriptor.depthAttachment.storeAction = .dontCare
        descriptor.depthAttachment.clearDepth = 1
        descriptor.stencilAttachment.texture = capture.depth
        descriptor.stencilAttachment.loadAction = .clear
        descriptor.stencilAttachment.storeAction = .dontCare
        return descriptor
    }

    /// The sky, the clouds, then the LOD groups, as the scene pass orders them.
    private func encodeWaterCubeContents(
        _ pass: (encoder: any MTL4RenderCommandEncoder, frustum: Frustum),
        groups: (opaque: [DrawGroup], alphaTested: [DrawGroup]),
        capture: WaterCubeCapture,
        slot: Int
    ) {
        let encoder = pass.encoder
        encoder.setRenderPipelineState(skyPipeline)
        encoder.setCullMode(.none)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        var state = ScenePassState(encoder: encoder, slot: slot, frustum: pass.frustum)
        encodeClouds(state: &state)
        encoder.setDepthStencilState(depthState)
        state.drawCursor = capture.drawCursor
        state.instanceCursor = capture.instanceCursor
        encode(
            groups: groups.opaque,
            pipelines: GroupPipelines(
                staticMesh: opaquePipeline, skinned: skinnedOpaquePipeline,
                morphedSkinned: morphedSkinnedOpaquePipeline
            ),
            state: &state
        )
        encode(
            groups: groups.alphaTested,
            pipelines: GroupPipelines(
                staticMesh: alphaTestPipeline, skinned: skinnedAlphaTestPipeline,
                morphedSkinned: morphedSkinnedAlphaTestPipeline
            ),
            state: &state
        )
        capture.drawCursor = state.drawCursor
        capture.instanceCursor = state.instanceCursor
        encoder.barrier(
            afterStages: .fragment, beforeQueueStages: .fragment, visibilityOptions: .device
        )
        encoder.endEncoding()
    }
}
