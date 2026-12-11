// The screen-space effects inside the image-space composite. They read the scene
// depth, so a frame with any of them on grades through the split pass, and the split
// copies the depth beside the colour (docs/rendering/post-effects.md).

import Metal
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

/// The depth copy the composite reads; `copy` is nil when the frame has no effect on.
struct PostEffectDepthCopy {
    let copy: any MTLTexture?
}

extension Renderer {
    private var postEffectsRun: Bool {
        postEffects.isActive && frameInput.orthographicWidth == nil
            && waterDepth.unproject != nil && !isRenderDebugActive
    }

    /// The effects that need nothing but their bit.
    private var screenOnlyEffectFlags: UInt32 {
        var flags: UInt32 = 0
        if postEffects.imageFlare { flags |= UInt32(PostEffectFlag.imageFlare.rawValue) }
        if postEffects.fxaa { flags |= UInt32(PostEffectFlag.antiAliasing.rawValue) }
        if postEffects.snowSubsurface { flags |= UInt32(PostEffectFlag.snowSubsurface.rawValue) }
        return flags
    }

    /// Nil when no effect is on, or the frame has no perspective depth to read, as in the
    /// local map's view without perspective.
    func postEffectUniforms(_ parameters: ImageSpaceParameters) -> PostEffectUniforms? {
        guard postEffectsRun else { return nil }
        let viewProjection = sceneProjection * frameInput.view.viewMatrix()
        var uniforms = PostEffectUniforms()
        uniforms.inverseViewProjection = viewProjection.inverse
        uniforms.projection = SIMD4(
            sceneProjection.columns.0.x, sceneProjection.columns.1.y, 0, 0
        )
        if postEffects.ambientOcclusion {
            uniforms.effects |= UInt32(PostEffectFlag.ambientOcclusion.rawValue)
            uniforms.ambientOcclusion = SIMD4(
                PostEffectSettings.ambientOcclusionRadius,
                0,
                PostEffectSettings.ambientOcclusionBias,
                PostEffectSettings.ambientOcclusionFadeDistance
            )
            setHistoryCamera(&uniforms)
        }
        if postEffects.indirectLight {
            uniforms.effects |= UInt32(PostEffectFlag.indirectLight.rawValue)
            setHistoryCamera(&uniforms)
            uniforms.indirectLight = SIMD4(
                PostEffectSettings.indirectLightRadius, PostEffectSettings.indirectLightStrength,
                PostEffectSettings.indirectLightBias, 0
            )
        }
        uniforms.effects |= screenOnlyEffectFlags
        if postEffects.reflections {
            setReflection(&uniforms, viewProjection: viewProjection)
        }
        // The game turns volumetric light off in interiors by default; an interior cell
        // brings its own lighting.
        if postEffects.volumetricLight, scene.lighting == nil {
            uniforms.effects |= UInt32(PostEffectFlag.volumetricLight.rawValue)
            setHistoryCamera(&uniforms)
            setVolumetricLight(&uniforms)
        }
        if postEffects.depthOfField, parameters.depthOfField.x > 0 {
            uniforms.effects |= UInt32(PostEffectFlag.depthOfField.rawValue)
            uniforms.depthOfField = SIMD4(parameters.depthOfField, 0)
            uniforms.depthOfFieldMode = SIMD4(
                parameters.depthOfFieldKeepsSkySharp ? 0 : 1,
                Float(parameters.depthOfFieldSides.rawValue),
                parameters.depthOfFieldUsesTarget ? 1 : 0, depthOfFieldFocus.centreWeight
            )
        }
        if
            postEffects.lensFlare, let sky = frameCelestial,
            let sun = sunScreenPosition(viewProjection)
        {
            let strength = LensFlareMath.strength(sky)
            if strength > 0 {
                uniforms.effects |= UInt32(PostEffectFlag.lensFlare.rawValue)
                uniforms.lensFlare = SIMD4(sun.x, sun.y, strength, drawableAspectRatio)
            }
        }
        return uniforms.effects == 0 ? nil : uniforms
    }

    private func setReflection(_ uniforms: inout PostEffectUniforms, viewProjection: float4x4) {
        uniforms.effects |= UInt32(PostEffectFlag.reflection.rawValue)
        setHistoryCamera(&uniforms)
        uniforms.viewProjection = viewProjection
        let planes = Self.depthPlanes(sceneProjection)
        uniforms.reflection = SIMD4(
            0, planes.near, planes.far, PostEffectSettings.reflectionHistoryScale
        )
    }

    /// Marks whether the pass's history holds last frame, in the field its trace reads.
    private static func setHistoryHolds(
        _ holds: Float, for flag: PostEffectFlag, in uniforms: inout PostEffectUniforms
    ) {
        switch flag {
        case .ambientOcclusion: uniforms.previousCamera.w = holds
        case .indirectLight: uniforms.indirectLight.w = holds
        case .reflection: uniforms.reflection.x = holds
        default: uniforms.volumetricLight.y = holds
        }
    }

    /// The camera and last frame's view, so the trace finds the pixel in its history.
    private func setHistoryCamera(_ uniforms: inout PostEffectUniforms) {
        let camera = frameInput.view.position
        uniforms.camera = SIMD4(camera, Float(frameIndex % 1024))
        uniforms.previousViewProjection = imageSpacePass.previousViewProjection ?? .init(1)
        uniforms.previousCamera = SIMD4(imageSpacePass.previousCamera ?? camera, 0)
        let reach = PostEffectSettings.ambientOcclusionRadius
        let reachSquared = reach * reach
        uniforms.ambientOcclusionCurve = SIMD4(
            PostEffectSettings
                .ambientOcclusionIntensity / (reachSquared * reachSquared * reachSquared),
            PostEffectSettings.ambientOcclusionContrastExponent,
            PostEffectSettings.ambientOcclusionHistoryDifference,
            PostEffectSettings.ambientOcclusionHistoryDepth
        )
    }

    /// Traces the occlusion, the indirect light, and the applied volumetric light the
    /// composite reads, after the scene copies and the grid. Each pass uses its history
    /// only when last frame traced into it.
    func encodeHistoryPasses(
        _ encoder: any MTL4ComputeCommandEncoder,
        post: inout PostEffectUniforms?,
        inputs: (depth: any MTLTexture, scene: any MTLTexture),
        slot: Int
    ) {
        guard var uniforms = post else { return }
        let ready = historyPassEntries.filter { entry in
            guard uniforms.effects & UInt32(entry.flag.rawValue) != 0 else { return false }
            guard entry.pass.prepare(matching: inputs.scene, residency: targetResidency) else {
                uniforms.effects &= ~UInt32(entry.flag.rawValue)
                return false
            }
            let holds: Float = entry.pass.historyHolds(frame: frameIndex) ? 1 : 0
            Self.setHistoryHolds(holds, for: entry.flag, in: &uniforms)
            return true
        }
        post = uniforms
        guard !ready.isEmpty else { return }
        encoder.barrier(
            afterEncoderStages: [.blit, .dispatch], beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
        let address = postUniformAddress(slot: slot)
        let surface = imageSpacePass.surface
        let tracesSurfaces = ready.contains { $0.flag != .volumetricLight }
        if tracesSurfaces {
            guard surface.prepare(matching: inputs.scene, residency: targetResidency) else {
                for entry in ready {
                    uniforms.effects &= ~UInt32(entry.flag.rawValue)
                }
                post = uniforms
                return
            }
            surface.encode(encoder, uniforms: address, depth: inputs.depth)
            markComputeStep(.postSurface, encoder: encoder)
        }
        let traced = PostHistoryInputs(
            uniforms: address, depth: inputs.depth, scene: inputs.scene,
            normals: tracesSurfaces ? surface.normals : nil,
            depthPyramid: tracesSurfaces ? surface.depthPyramid : nil,
            volumetricGrid: imageSpacePass.volumetricLight.grid
        )
        for entry in ready {
            entry.pass.encode(encoder, inputs: traced, frame: frameIndex) {
                markComputeStep(entry.timed, encoder: encoder)
            }
            if let blur = entry.timedBlur {
                markComputeStep(blur, encoder: encoder)
            }
            if let result = entry.pass.result {
                argumentTable.setTexture(result.gpuResourceID, index: entry.index.rawValue)
            }
        }
    }

    private var historyPassEntries: [HistoryPassEntry] {
        [
            HistoryPassEntry(
                pass: imageSpacePass.occlusion, flag: .ambientOcclusion, index: .postOcclusion,
                timed: .ambientOcclusion, timedBlur: .ambientOcclusionBlur
            ),
            HistoryPassEntry(
                pass: imageSpacePass.indirectLight, flag: .indirectLight, index: .postIndirectLight,
                timed: .indirectLight, timedBlur: .indirectLightBlur
            ),
            HistoryPassEntry(
                pass: imageSpacePass.reflection, flag: .reflection, index: .postReflection,
                timed: .reflection, timedBlur: nil
            ),
            HistoryPassEntry(
                pass: imageSpacePass.volumetricApply, flag: .volumetricLight,
                index: .postVolumetricLight,
                timed: .volumetricLightApply, timedBlur: .volumetricLightBlur
            )
        ]
    }

    /// The near and far planes of a perspective projection with depth 0 at the near plane
    /// and 1 at the far plane. An infinite far plane reads as a large distance.
    nonisolated static func depthPlanes(_ projection: float4x4) -> (near: Float, far: Float) {
        let scale = projection.columns.2.z
        let offset = projection.columns.3.z
        let near = scale == 0 ? 1 : offset / scale
        let far = abs(1 + scale) < 1e-7 ? 1_000_000 : offset / (1 + scale)
        return (abs(near), abs(far))
    }

    /// This slot's `PostEffectUniforms` on the GPU.
    func postUniformAddress(slot: Int) -> UInt64 {
        imageSpacePass.postUniformBuffer.gpuAddress
            + UInt64(ImageSpacePassResources.postUniformStride * slot)
    }

    /// Fills the volumetric light grid from the sun cascades, for the apply pass to read.
    func encodeVolumetricLight(
        _ encoder: any MTL4ComputeCommandEncoder,
        post: inout PostEffectUniforms?,
        frameOffset: Int,
        slot: Int
    ) {
        let flag = UInt32(PostEffectFlag.volumetricLight.rawValue)
        guard var uniforms = post, uniforms.effects & flag != 0 else { return }
        let pass = imageSpacePass.volumetricLight
        guard
            pass.prepare(postEffects.volumetricGrid, device: device, residency: targetResidency),
            pass.grid != nil
        else {
            uniforms.effects &= ~flag
            post = uniforms
            return
        }
        pass.encode(
            encoder,
            inputs: VolumetricLightInputs(
                frameUniforms: frameUniformBuffer.gpuAddress + UInt64(frameOffset),
                uniforms: postUniformAddress(slot: slot),
                shadowMap: shadow.map, shadowSampler: shadow.sampler
            )
        )
        markComputeStep(.volumetricLight, encoder: encoder)
    }

    /// Runs the image-based lens flare on the scene copy, for the composite to add.
    func encodeImageFlare(
        _ encoder: any MTL4ComputeCommandEncoder,
        post: inout PostEffectUniforms?,
        scene: any MTLTexture,
        slot: Int
    ) {
        let flag = UInt32(PostEffectFlag.imageFlare.rawValue)
        guard var uniforms = post, uniforms.effects & flag != 0 else { return }
        let pass = imageSpacePass.imageFlare
        guard pass.prepare(matching: scene, residency: targetResidency) else {
            uniforms.effects &= ~flag
            post = uniforms
            return
        }
        uniforms.imageFlare.x = pass.historyHolds(frame: frameIndex) ? 1 : 0
        post = uniforms
        encoder.barrier(
            afterEncoderStages: [.blit, .dispatch], beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
        pass.encode(
            encoder,
            uniforms: postUniformAddress(slot: slot),
            scene: scene,
            frame: frameIndex
        )
        markComputeStep(.imageFlare, encoder: encoder)
        if let result = pass.result {
            argumentTable.setTexture(
                result.gpuResourceID, index: TextureIndex.postImageFlare.rawValue
            )
        }
    }

    /// The weather's `VOLI` values (docs/rendering/post-effects.md#volumetric-light).
    private func setVolumetricLight(_ uniforms: inout PostEffectUniforms) {
        let look = volumetricLight.clamped
        uniforms.volumetricLight = SIMD4(
            look.intensity, 0, look.samplingRangeFactor,
            look.phaseFunctionScattering
        )
        // The frame's sun colour carries the image space sunlight scale, which only the
        // lit shaders take; the weight undoes it.
        let sunlight = max(lightScales.sunlight, 0.001)
        uniforms.volumetricColour = SIMD4(
            look.color * look.customColorContribution,
            (1 - look.customColorContribution) / sunlight
        )
        uniforms.volumetricDensity = SIMD4(
            look.densityContribution,
            PostEffectSettings.volumetricCellPerDensitySize * look.densitySize,
            PostEffectSettings.volumetricDriftPerWindSpeed * look.densityWindSpeed,
            PostEffectSettings.volumetricFallPerFallingSpeed * look.densityFallingSpeed
        )
        uniforms.volumetricPhase = SIMD4(
            look.phaseFunctionContribution, PostEffectSettings.volumetricNearPlane, 0, 0
        )
    }

    /// Outdoors under a sky only; nil when the sun is behind the camera or set.
    private func sunScreenPosition(_ viewProjection: float4x4) -> SIMD2<Float>? {
        guard frameCelestial != nil else { return nil }
        return LensFlareMath.sunScreenPosition(
            viewProjection: viewProjection, camera: frameInput.view.position,
            toSun: -exteriorSunTravelDirection
        )
    }

    /// Nil when the grade needs a depth copy and none can be made.
    func postEffectDepthCopy(
        _ grade: ImageSpaceGrade,
        descriptor: MTL4RenderPassDescriptor
    ) -> PostEffectDepthCopy? {
        guard grade.post != nil else { return PostEffectDepthCopy(copy: nil) }
        guard
            let depth = descriptor.depthAttachment.texture,
            let copy = keptCopy(matching: depth, at: \.postEffectDepth, label: "PostEffectDepth")
        else { return nil }
        return PostEffectDepthCopy(copy: copy)
    }
}

/// One traced pass the composite reads: its switch and the slot its result binds to.
private struct HistoryPassEntry {
    let pass: PostHistoryPass
    let flag: PostEffectFlag
    let index: TextureIndex
    let timed: GPUPass
    let timedBlur: GPUPass?
}
