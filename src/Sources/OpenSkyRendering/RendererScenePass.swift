public import Metal
import MetalKit
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
public import simd

extension Renderer {
    /// Mutable state threaded through one scene pass's encoders: the open
    /// encoder + frame slot + frustum, the running cursors into the
    /// per-draw uniform ring (visible groups) and the per-instance
    /// transform ring (visible instances), and the accumulating draw stats.
    public struct ScenePassState {
        public let encoder: any MTL4RenderCommandEncoder
        public let slot: Int
        var frustum: Frustum
        /// The fill mode this frame's geometry draws under — `.lines` in the
        /// wireframe debug view. Encoded once at the top of the pass; the
        /// billboard layer forces `.fill` and restores this value, because a
        /// wireframed particle quad is noise rather than diagnosis.
        var fillMode = MTLTriangleFillMode.fill
        var drawCursor = 0
        var instanceCursor = 0
        public var stats = SceneDrawStats()
        /// The scene list `encode(groups:)` draws, so the GPU-culled groups take the
        /// indirect path. Nil for lists outside the scene.
        var cullList: GPUCullList?
        /// Set while a scene list draws: each group then sets its material's depth flags.
        var materialDepth: MaterialDepthMode?
        /// Set while `encodeBlendedGroups` draws: a fading sky static draws only then.
        var isBlendedPass = false
        /// Set while the blood of one weapon draws; weapon-blood groups draw only then.
        var weaponBloodAlpha: Float?
        /// The material textures the argument table holds during one run of group draws.
        var boundTextures = BoundTextures()
        /// No instance of the group that draws now is fading or cut by a membrane.
        var drawsWhole = false
    }

    /// Writes this frame's uniforms into its 256-byte-aligned slot and
    /// returns the byte offset of that slot. `viewProjection` is computed by
    /// the caller (encodeScenePass shares it with the frustum). Sun/ambient
    /// come from the injected SceneCamera.
    private func updateFrameUniforms(slot: Int, viewProjection: float4x4) -> Int {
        let offset = Self.alignedFrameUniformsSize * slot
        let light = frameLight()
        var uniforms = FrameUniforms(
            viewProjectionMatrix: viewProjection,
            cameraPosition: frameInput.view.position,
            sunDirection: light.sunDirection,
            sunColor: light.sunColor, effectLightColor: light.effectLightColor,
            ambientColor: light.ambientColor,
            directionalAmbientPositiveX: light.ambient.positiveX,
            directionalAmbientNegativeX: light.ambient.negativeX,
            directionalAmbientPositiveY: light.ambient.positiveY,
            directionalAmbientNegativeY: light.ambient.negativeY,
            directionalAmbientPositiveZ: light.ambient.positiveZ,
            directionalAmbientNegativeZ: light.ambient.negativeZ,
            fogNearColor: light.fog.nearColor,
            fogFarColor: light.fog.farColor,
            fogDistances: light.fog.distances,
            fogEnabled: light.fog.enabled,
            timeOfDayHours: frameInput.timeOfDay, animationTime: animationTime,
            shadowViewProjections: (
                shadowCascadeMatrix(0), shadowCascadeMatrix(1), shadowCascadeMatrix(2)
            ),
            shadowCascadeSplits: shadowCascadeSplitBounds(),
            cameraForward: frameInput.view.forward, shadowsEnabled: shadowsActiveThisFrame ? 1 : 0,
            shadowInverseResolution: 1 / Float(shadow.map.width),
            shadowSampleRadius: shadowSampleRadius,
            weatherSkyEnabled: weatherSkyMode(light),
            weatherSkyUpperColor: light.weatherSky?.skyUpper ?? .zero,
            weatherSkyLowerColor: light.weatherSky?.skyLower ?? .zero,
            weatherHorizonColor: light.weatherSky?.horizon ?? .zero,
            weatherSunColor: light.weatherSky?.sun ?? .zero,
            weatherGlareColor: light.weatherSky?.sunGlare ?? .zero,
            cameraRight: frameInput.view.right,
            cameraUp: simd_normalize(simd_cross(frameInput.view.right, frameInput.view.forward)),
            grassWind: frameGrassWind,
            grassFadeDistances: frameGrassFadeDistances,
            treeWind: frameTreeWind,
            debugMode: renderDebug.mode.rawValue,
            shadingTerms: light.terms(shadingTerms).rawValue,
            sceneDepthUnproject: sceneDepthUnproject,
            terrainLODBrightening: terrainLODBrightness.uniform,
            precipitationOcclusion: precipitationOcclusionView ?? matrix_identity_float4x4,
            precipitationOcclusionEnabled: precipitationOcclusionView == nil ? 0 : 1,
            focusShadowViewProjections: (
                focusShadows.view(0), focusShadows.view(1),
                focusShadows.view(2), focusShadows.view(3)
            ),
            focusShadowStrengths: focusShadows.strengths,
            focusShadowExtents: focusShadows.extents,
            focusShadowCount: UInt32(focusShadows.views.count),
            focusShadowBias: focusShadows.bias,
            screenSpaceReflections: waterDepth.reflects ? 1 : 0,
            characterLight: characterLightUniform,
            grassLight: SIMD4(light.grassSunColor, grassOutputScale(fog: light.fog)),
            snowRim: compositeAddsSnow(fog: light.fog) ? 1 : 0,
            litOutputScale: EyeAdaptation.sceneScale
        )
        unsafe frameUniformBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<FrameUniforms>.size)
        return offset
    }

    /// Writes one group's material scalars into the ring and returns the
    /// byte offset. Ring stride is the (possibly regrown) slot capacity,
    /// not drawCount. Matrices live per instance (writeVisibleInstances).
    private func updateDrawUniforms(
        at cursor: (slot: Int, draw: Int),
        group: DrawGroup,
        pointLightCount: Int,
        alphaScale: Float
    ) -> (offset: Int, surface: SurfaceClass) {
        let (slot, draw) = cursor
        let offset = Self.alignedDrawUniformsSize * (slot * drawUniformSlotCapacity + draw)
        let material = group.material
        let effect = material.effect
        let scalars = material.scalars(at: materialTime(of: group))
        let bones = group.treeBones
        var uniforms = DrawUniforms(
            uvOffset: scalars.uvOffset,
            uvScale: scalars.uvScale,
            materialAlpha: scalars.alpha * alphaScale,
            alphaThreshold: material.alphaTestThreshold ?? 0,
            pointLightCount: UInt32(pointLightCount),
            receivesShadows: group.receivesShadows ? 1 : 0,
            layerCategory: group.layer.rawValue,
            // Only the blended pass runs after the scene depth copy, so only it fades soft.
            effectFlags: (effect?.flags ?? 0)
                & (group.drawsBlended ? ~0 : ~UInt32(EffectFlag.soft.rawValue)),
            effectBaseColor: scalars.effectBaseColor,
            effectFalloff: scalars.effectFalloff,
            effectBaseColorScale: scalars.effectBaseColorScale,
            effectSoftDepth: effect?.softDepth ?? 0,
            effectLightingInfluence: effect?.lightingInfluence ?? 0,
            additiveBlend: UInt32(material.additiveBlend?.rawValue ?? 0),
            materialFlags: material.surface.flags,
            packsSnow: imageSpacePass.snowSubsurface.isCollecting ? 1 : 0,
            specular: scalars.specular,
            emissive: scalars.emissive,
            lightingEffects: material.surface.lightingEffects,
            tintColor: material.surface.tintColor,
            multiLayer: material.surface.multiLayer,
            projectedDirection: material.surface.projected?.direction ?? .zero,
            projectedParameters: projectedParameters(material.surface),
            projectedColor: material.surface.projected?.color ?? .zero,
            windMotion: TreeMotion.uniform(
                group.instances.first?.treeMotion, windWeighted: material.drawState.windWeighted
            ),
            treeBoneAmplitude: bones.amplitude,
            treeBoneFrequency: bones.frequency,
            treeBoneShare: bones.share(detailPerUnit: treeDetailPerUnit),
            billboardPivot: group.mesh.billboard.map { SIMD4($0.pivot, Float($0.mode) + 1) }
                ?? .zero,
            billboardRotation: group.mesh.billboard?.rotation.vector ?? SIMD4(0, 0, 0, 1)
        )
        unsafe drawUniformBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<DrawUniforms>.size)
        return (offset, SolidSurfaceRule.surfaceClass(uniforms))
    }

    /// Writes the group's frustum-surviving instance transforms tightly
    /// packed from the current instance cursor; returns the visible count
    /// and the byte offset the group's draw binds the transform ring at.
    /// Total written per frame <= scene.instanceCount <= ring capacity.
    private func writeVisibleInstances(
        of group: DrawGroup,
        state: inout ScenePassState
    ) -> (written: Int, byteOffset: Int) {
        let stride = MemoryLayout<InstanceTransform>.stride
        let base = state.slot * instanceSlotCapacity + state.instanceCursor
        var written = 0
        let holes = effects.holes.isEmpty ? nil : effects.holes.cuts(
            group: group,
            rigs: frameInput.rigs
        )
        for placed in group.instances {
            guard var transforms = visibleTransform(of: placed, state: &state) else { continue }
            if let cut = holes?(placed) {
                transforms.grassParameters.x = cut.x
                transforms.grassParameters.y = cut.y
            }
            state.drawsWhole = state.drawsWhole && SolidSurfaceRule.allows(transforms)
            unsafe instanceTransformBuffer.contents()
                .advanced(by: (base + written) * stride)
                .copyMemory(from: &transforms, byteCount: MemoryLayout<InstanceTransform>.size)
            written += 1
        }
        state.instanceCursor += written
        state.stats.drawnInstances += written
        return (written, base * stride)
    }

    /// The transform `placed` draws with, or nil when a cull drops it.
    func visibleTransform(
        of placed: DrawInstance,
        state: inout ScenePassState
    ) -> InstanceTransform? {
        // The live pose of a reference a rigid body owns, and the baked one
        // for everything else (RendererDynamicPose.swift).
        let instance = drawn(placed)
        if roomCulling.visibility?.contains(room: instance.room) == false {
            state.stats.culledInstances += 1
            state.stats.roomCulledInstances += 1
            return nil
        }
        let alphaFade = max(skyStaticFade(of: instance), instance.alphaFade)
        guard
            !instance.isRainRipple || rainRippleStrength > 0,
            SkyStaticPass.draws(
                fade: alphaFade, changesPass: instance.fadeChangesPass,
                inBlendedPass: state.isBlendedPass
            ),
            instance.bounds.map(state.frustum.intersects) != false,
            let distanceFade = distanceFade(of: instance)
        else {
            state.stats.culledInstances += 1
            return nil
        }
        return InstanceTransform(
            modelMatrix: instance.modelMatrix,
            normalMatrix: instance.normalMatrix,
            instanceColor: instance.instanceColor(regions: regionEmittance.colours),
            grassParameters: SIMD4(
                0, 0, instance.isRainRipple ? 1 - rainRippleStrength : alphaFade,
                max(fadeOut(of: instance), distanceFade)
            )
        )
    }

    /// The pipelines one `encode(groups:)` call picks from, by mesh kind.
    struct GroupPipelines {
        let staticMesh: any MTLRenderPipelineState
        let skinned: any MTLRenderPipelineState
        let morphedSkinned: any MTLRenderPipelineState
        /// Replaces the others for the groups that `SolidSurfaceRule` accepts.
        var solid: SolidPipelines?

        /// Debug channels replace the shaded surface for every geometry path at
        /// once, so the shipping set is swapped here rather than at each caller.
        func resolved(debug: DebugRenderPipelines?) -> Self {
            guard let debug else { return self }
            return Self(
                staticMesh: debug.staticMesh, skinned: debug.skinned,
                morphedSkinned: debug.morphedSkinned
            )
        }

        func pipeline(for group: DrawGroup, surface: SurfaceClass) -> any MTLRenderPipelineState {
            if surface != .any, let solid {
                return solid.pipeline(for: group, isPlain: surface == .plain)
            }
            return group.faceMorph != nil ? morphedSkinned
                : (group.mesh.isSkinned ? skinned : staticMesh)
        }
    }

    /// Encodes instanced draw groups: cull per instance, write visible transforms, bind
    /// the ring at the group offset, draw once. Empty groups encode nothing. Internal,
    /// so the first-person arms use the same path. `skippingBlended` leaves the
    /// blended groups to `encodeBlendedGroups`.
    func encode(
        groups: [DrawGroup],
        pipelines shipping: GroupPipelines,
        skippingBlended: Bool = false,
        state: inout ScenePassState
    ) {
        let pipelines = shipping.resolved(debug: isRenderDebugActive ? debugPipelines : nil)
        let layers = effectiveRenderLayers
        state.boundTextures = BoundTextures()
        // Pipeline bound lazily: an all-culled list encodes nothing. Model
        // ordering is retained, so switch only when rigid/skinned kind does.
        var boundPipeline: ObjectIdentifier?
        // By index, because a loop variable would copy each group of another layer.
        for index in groups.indices where layers.contains(groups[index].layer) {
            let group = groups[index]
            guard !skippingBlended || !(group.drawsBlended || group.drawsRefraction) else {
                continue
            }
            encode(
                (group, index), pipelines: pipelines,
                boundPipeline: &boundPipeline, state: &state
            )
        }
    }

    /// Draws one group; `index` is its place in the list the cull pass saw.
    func encode(
        _ entry: (group: DrawGroup, index: Int),
        pipelines: GroupPipelines,
        boundPipeline: inout ObjectIdentifier?,
        state: inout ScenePassState
    ) {
        let (group, index) = entry
        guard
            !group.isWeaponBlood || state.weaponBloodAlpha != nil,
            let visible = visibleInstances(of: group, at: index, state: &state)
        else { return }
        // Running visible-group cursor indexes the uniform ring:
        // visible groups <= scene.drawCount <= ring capacity.
        let lightOffset = group.instances.first?.receivesPointLights == true
            ? writePointLights(
                reaching: group.lightingSphere,
                target: PointLightTarget(room: group.lightingRoom),
                slot: state.slot,
                draw: state.drawCursor
            )
            : PointLightRange()
        let (uniformOffset, surface) = updateDrawUniforms(
            at: (state.slot, state.drawCursor),
            group: group,
            // An effect shape takes no light from a shadow-casting light.
            pointLightCount: group.material.effect == nil
                ? lightOffset.count : lightOffset.unshadowedCount,
            alphaScale: state.weaponBloodAlpha ?? 1
        )
        let pipeline = pipelines.pipeline(for: group, surface: state.drawsWhole ? surface : .any)
        if boundPipeline != ObjectIdentifier(pipeline) {
            state.encoder.setRenderPipelineState(pipeline)
            boundPipeline = ObjectIdentifier(pipeline)
        }
        state.drawCursor += 1
        state.stats.drawCalls += 1
        if group.mesh.billboard != nil {
            state.stats.billboardDrawCalls += 1
        }
        argumentTable.setAddress(
            group.mesh.vertexBuffer.gpuAddress,
            index: BufferIndex.vertices.rawValue
        )
        bindSkinningBuffers(for: group.mesh, slot: state.slot)
        bindFaceMorph(group.faceMorph, slot: state.slot)
        argumentTable.setAddress(
            drawUniformBuffer.gpuAddress + UInt64(uniformOffset),
            index: BufferIndex.drawUniforms.rawValue
        )
        argumentTable.setAddress(visible.address, index: BufferIndex.instanceTransforms.rawValue)
        argumentTable.setAddress(
            pointLightBuffer.gpuAddress + UInt64(lightOffset.byteOffset),
            index: BufferIndex.pointLights.rawValue
        )
        bindMaterialTextures(group.material, bound: &state.boundTextures)
        if let mode = state.materialDepth {
            applyDrawState(
                of: group.material, mode: mode, skinned: group.mesh.isSkinned, state: state
            )
        }
        state.encoder.setCullMode(group.material.doubleSided ? .none : .back)
        drawVisible(group.mesh, visible, state: state)
        recordWindMotion(group, visible: visible, uniformOffset: uniformOffset, state: state)
    }

    /// The group's surviving instances for the camera, or nil when none survive.
    private func visibleInstances(
        of group: DrawGroup,
        at index: Int,
        state: inout ScenePassState
    ) -> VisibleInstances? {
        state.drawsWhole = true
        switch gpuVisibility(
            of: index, in: state.cullList, view: (0, state.frustum), slot: state.slot
        ) {
        case .skipped:
            return nil
        case let .drawn(visible, isWhole):
            state.drawsWhole = isWhole
            return visible
        case .cpu:
            let isTree = group.instances.first?.treeMotion != nil
            if group.mesh.lodIndexCounts.count == 3, meshLODDistances.isOn(forTree: isTree) {
                return writeVisibleLevels(of: group, state: &state)
            }
            let run = writeVisibleInstances(of: group, state: &state)
            guard run.written > 0 else { return nil }
            return .packed(
                count: run.written,
                address: instanceTransformBuffer.gpuAddress + UInt64(run.byteOffset)
            )
        }
    }

    func bindSkinningBuffers(for mesh: RenderMesh, slot: Int) {
        guard
            let skinning = mesh.skinningBuffer,
            let matrices = mesh.boneMatrixBuffer
        else { return }
        argumentTable.setAddress(
            skinning.gpuAddress,
            index: BufferIndex.skinningAttributes.rawValue
        )
        argumentTable.setAddress(
            matrices.gpuAddress + UInt64(mesh.boneMatrixOffset(slot: slot)),
            index: BufferIndex.boneMatrices.rawValue
        )
        if let pivots = mesh.bonePivotBuffer {
            argumentTable.setAddress(pivots.gpuAddress, index: BufferIndex.bonePivots.rawValue)
        }
        prepareBoneMatricesOnce(for: mesh, slot: slot)
    }

    /// Copies a skinned mesh's palette into this frame's slot at most once —
    /// the shadow and scene passes both bind skinned casters, but the CPU
    /// palette is identical across both within one frame, so a second copy is
    /// pure waste. frameBonePrepared resets at the top of each frame's encode.
    func prepareBoneMatricesOnce(for mesh: RenderMesh, slot: Int) {
        guard frameBonePrepared.insert(ObjectIdentifier(mesh)).inserted else { return }
        mesh.prepareBoneMatrices(slot: slot)
    }

    /// The frame-wide bindings every draw in the pass shares: this frame's
    /// uniform slot, the world sampler, and the shadow cascade array with its
    /// compare sampler (bound even with shadows off so validation stays clean).
    func bindScenePassFrameArguments(
        encoder: any MTL4RenderCommandEncoder,
        frameOffset: Int
    ) {
        encoder.label = "Static Mesh Encoder"
        encoder.setFrontFacing(.counterClockwise)
        // The object and mesh stages draw mesh-shader grass.
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment, .object, .mesh])
        argumentTable.setAddress(
            frameUniformBuffer.gpuAddress + UInt64(frameOffset),
            index: BufferIndex.frameUniforms.rawValue
        )
        argumentTable.setSamplerState(
            sampler.gpuResourceID,
            index: SamplerIndex.trilinear.rawValue
        )
        argumentTable.setTexture(
            shadow.map.gpuResourceID,
            index: TextureIndex.shadowMap.rawValue
        )
        argumentTable.setTexture(
            (auxiliaryShadow?.map ?? shadow.map).gpuResourceID,
            index: TextureIndex.auxiliaryShadowMap.rawValue
        )
        argumentTable.setTexture(
            (pointShadowMap?.map ?? shadow.map).gpuResourceID,
            index: TextureIndex.pointShadowMap.rawValue
        )
        argumentTable.setSamplerState(
            shadow.sampler.gpuResourceID,
            index: SamplerIndex.shadowCompare.rawValue
        )
        bindRayTracedScene(argumentTable)
    }

    /// The opaque groups, the terrain, and the alpha-tested groups, in that order.
    private func encodeSceneGeometry(state: inout ScenePassState) {
        imageSpacePass.snowSubsurface.isCollecting = imageSpacePass.snowSubsurface.runs
        defer { imageSpacePass.snowSubsurface.isCollecting = false }
        state.cullList = .opaque
        state.materialDepth = .writes
        let rayTraced = rayTracedPipelines
        encode(
            groups: frameDrawGroups.opaque,
            pipelines: GroupPipelines(
                staticMesh: rayTraced?.opaque ?? opaquePipeline, skinned: skinnedOpaquePipeline,
                morphedSkinned: morphedSkinnedOpaquePipeline,
                solid: rayTraced == nil ? solidPipelines : nil
            ),
            state: &state
        )
        endMaterialDrawState(state: &state)
        encodeTerrain(items: scene.terrain, state: &state)
        state.cullList = .alphaTested
        state.materialDepth = .writes
        encode(
            groups: frameDrawGroups.alphaTested,
            pipelines: GroupPipelines(
                staticMesh: rayTraced?.alphaTest ?? alphaTestPipeline,
                skinned: skinnedAlphaTestPipeline,
                morphedSkinned: morphedSkinnedAlphaTestPipeline
            ),
            skippingBlended: true,
            state: &state
        )
        state.cullList = nil
        endMaterialDrawState(state: &state)
    }

    public func encodeScenePass(
        descriptor target: MTL4RenderPassDescriptor,
        slot: Int,
        projection: float4x4,
        interpolatedTarget: MTL4RenderPassDescriptor? = nil
    ) -> Bool {
        let view = frameInput.view.viewMatrix()
        // Upscaling renders the scene smaller with a jittered projection. Culling keeps
        // the unjittered frustum, so both paths cull the same instances.
        let upscaleFrame = beginUpscaleFrame(
            target: target, interpolatedTarget: interpolatedTarget, projection: projection,
            view: view
        )
        let frustum = Frustum(viewProjection: projection * view)
        passTimer?.beginMainPass()
        planSceneDepthCopy(projection: upscaleFrame?.jitteredProjection ?? projection)
        let frameOffset = updateFrameUniforms(
            slot: slot,
            viewProjection: upscaleFrame?.jitteredViewProjection ?? projection * view
        )
        encodeWaterCube(frameOffset: frameOffset, slot: slot)
        target.colorAttachments[0].clearColor = sceneBackground
        let sceneTarget = upscaleFrame.map { upscaleSceneDescriptor($0, matching: target) }
            ?? target
        let grade = imageSpaceGrade(descriptor: sceneTarget, slot: slot)
        refraction.splits = refractionSplits()
        guard
            let descriptor = scenePassDescriptor(
                sceneTarget, grade: grade,
                storesDepth: splitsAfterOpaque || refraction.splits || drawsLocalMapLook
            ),
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: withSunProbe(descriptor, slot: slot)
            )
        else { return false }
        bindScenePassFrameArguments(encoder: encoder, frameOffset: frameOffset)
        var state = ScenePassState(encoder: encoder, slot: slot, frustum: frustum)
        guard
            encodeSceneLayers(descriptor: descriptor, frameOffset: frameOffset, state: &state)
        else { return false }
        if let grade {
            guard
                encodeImageSpaceGrade(
                    grade, descriptor: descriptor, state: &state, frameOffset: frameOffset
                )
            else { return false }
        }
        guard encodeLocalMapLook(descriptor: descriptor, frameOffset: frameOffset, state: &state)
        else { return false }
        // World-space diagnostics remain depth-tested and sit below every
        // screen-space layer.
        encodeWorldOverlay(state: &state)
        if let upscaleFrame {
            guard
                let sceneDepth = descriptor.depthAttachment.texture,
                let upscaled = encodeUpscale(
                    upscaleFrame, into: (target, sceneDepth), state: state,
                    frameOffset: frameOffset
                )
            else { return false }
            state = upscaled
        }
        encodeScreenLayers(descriptor: target, state: &state)
        lastDrawStats = state.stats
        state.encoder.endEncoding()
        return true
    }

    /// Sky, world geometry, effects, and the first-person arms. False when the depth
    /// split cannot open its encoder.
    private func encodeSceneLayers(
        descriptor: MTL4RenderPassDescriptor,
        frameOffset: Int,
        state: inout ScenePassState
    ) -> Bool {
        let encoder = state.encoder
        if drawsWeatherSky, effectiveRenderLayers.contains(.sky) {
            encoder.setRenderPipelineState(skyPipeline)
            encoder.setCullMode(.none)
            encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
            encodeCelestial(state: &state)
            encodeClouds(state: &state)
        }
        encoder.setDepthStencilState(depthState)
        // Wireframe is a raster state rather than a channel, so it is set on the
        // encoder here and reset before the screen-space layers, which share this
        // encoder and would otherwise wireframe the HUD.
        state.fillMode = renderDebug.mode == .wireframe ? .lines : .fill
        encoder.setTriangleFillMode(state.fillMode)
        bindMembraneHoles()
        encodeSceneGeometry(state: &state)
        encodeSunProbe(state: &state)
        encodeGrass(groups: scene.grass, state: &state)
        // The split replaces the encoder, so later layers use `state.encoder`. It also runs the
        // snow subsurface pass, so nothing that blends draws before it.
        guard splitAfterOpaque(descriptor: descriptor, frameOffset: frameOffset, state: &state)
        else { return false }
        encodeMembranes(state: &state)
        encodeDecals(state: &state)
        encodeProjectedDecals(state: &state)
        encodeWater(items: drawnWater, state: &state)
        encodeBlendedGroups(state: &state)
        encodeWeaponBlood(state: &state)
        guard
            encodeRefraction(descriptor: descriptor, frameOffset: frameOffset, state: &state)
        else { return false }
        encodeParticles(
            items: sortedParticles(visibleParticles(activeParticles, frustum: state.frustum)),
            enabled: particlesEnabled,
            sorted: particleSortingEnabled,
            layer: activeParticleLayer,
            state: &state
        )
        encodeShaderParticles(state: &state)
        encodePrecipitation(state: &state)
        encodeMenuScene(descriptor: descriptor, state: &state)
        encodeFirstPersonArms(descriptor: descriptor, state: &state)
        state.encoder.setTriangleFillMode(.fill)
        return true
    }
}
