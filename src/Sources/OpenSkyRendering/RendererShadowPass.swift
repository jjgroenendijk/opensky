// Sun-shadow depth pre-pass, split from RendererScenePass.swift. It fits
// orthographic cascades to the camera frustum (ShadowCascadeMath) and renders the
// casters that intersect each cascade into one shadow-array slice. Water, sky,
// and LOD do not cast. Dedicated shadow rings keep it apart from the scene pass.

import Foundation
public import Metal
import OpenSkyFormatsCore
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
public import simd

/// Sun-shadow quality tier. Drives cascade count, shadow range, and
/// PCF tap count; `debug shadows` selects it. `.off` renders no shadow pass
/// (equivalent to `sunShadowsEnabled = false`, but a persisted user choice).
nonisolated public enum ShadowQuality: String, CaseIterable, Sendable {
    case off
    case low
    case high
}

/// Per-frame shadow-pass culling + draw accounting, mirror of SceneDrawStats:
/// deterministic evidence for the per-cascade caster-culling tests and budget
/// triage. Counts are summed across every rendered cascade.
nonisolated public struct ShadowDrawStats: Equatable, Sendable {
    /// drawIndexedPrimitives calls encoded (all cascades).
    public var drawCalls = 0
    /// Caster instances drawn after per-cascade frustum culling (static +
    /// terrain), summed across cascades.
    public var drawnInstances = 0
    /// (instance, cascade) pairs the frustum test skipped this frame.
    public var culledInstances = 0
    /// Cascade slices actually rendered (2 low, 3 high).
    public var cascadesRendered = 0

    public mutating func formMaximum(_ other: ShadowDrawStats) {
        drawCalls = max(drawCalls, other.drawCalls)
        drawnInstances = max(drawnInstances, other.drawnInstances)
        culledInstances = max(culledInstances, other.culledInstances)
        cascadesRendered = max(cascadesRendered, other.cascadesRendered)
    }

    public init(
        drawCalls: Int = 0,
        drawnInstances: Int = 0,
        culledInstances: Int = 0,
        cascadesRendered: Int = 0
    ) {
        self.drawCalls = drawCalls
        self.drawnInstances = drawnInstances
        self.culledInstances = culledInstances
        self.cascadesRendered = cascadesRendered
    }
}

extension Renderer {
    /// Per-cascade encode context: the open depth encoder plus the cascade's
    /// transform, caster-culling frustum, and this frame's ring slot.
    struct ShadowCascadeContext {
        let cascade: ShadowCascade
        let frustum: Frustum
        let encoder: any MTL4RenderCommandEncoder
        /// The cull view: 0 is the camera, so cascade `i` is `1 + i`. Negative culls on
        /// the CPU, for the auxiliary views the GPU cull does not know.
        let cullView: Int
        /// The view maps to a paraboloid; `cascade.viewProjection` then holds its shares.
        var isParaboloid = false

        func pipelines(of shadow: ShadowResources) -> ShadowPipelines {
            isParaboloid ? shadow.paraboloidPipelines : shadow.pipelines
        }
    }

    /// The list and view one `encodeCasterGroups` call draws.
    struct CasterPass {
        let list: GPUCullList
        let context: ShadowCascadeContext

        var alphaTested: Bool {
            list == .alphaTested
        }
    }

    /// Running cursors + stats threaded through one frame's cascade encodes.
    /// `base` is this frame slot's shadow instance-ring origin; `instanceCursor`
    /// advances as each cascade appends its surviving-caster run.
    struct ShadowPassState {
        let slot: Int
        let base: Int
        var instanceCursor = 0
        var drawCursor = 0
        var stats = ShadowDrawStats()
        /// Nil writes into the cascade rings; an auxiliary view has its own.
        var rings: AuxiliaryShadowRings?
    }

    // MARK: - Quality parameters

    /// Shadows render this frame only when both the dev toggle and a non-off
    /// quality allow it — `H` flips the toggle without losing the quality.
    public var shadowRenders: Bool {
        sunShadowsEnabled && shadowQuality != .off
    }

    /// Cascades to render: 2 for low (cheaper), 3 for high. The shadow map
    /// keeps all ShadowConstantCascadeCount slices allocated either way; low
    /// simply renders fewer and the shader pads the unused splits.
    var shadowCascadeCount: Int {
        shadowQuality == .low ? 2 : ShadowConstant.cascadeCount.rawValue
    }

    /// Sun-shadow far bound for the active quality.
    var activeShadowDistance: Float {
        let distance = shadowSettings.distance ?? Self.shadowDistance
        return shadowQuality == .low ? min(distance, Self.shadowDistanceLow) : distance
    }

    /// PCF kernel radius bound into FrameUniforms: 0 -> single compare tap
    /// (low), 1 -> the 3x3 kernel (high). Read by sunShadowFactor.
    var shadowSampleRadius: UInt32 {
        shadowQuality == .low ? 0 : 1
    }

    /// Shadow instance-ring slots one frame slot can need: every scene
    /// instance drawn in every cascade (per-cascade contiguous runs).
    public var shadowInstanceSlotCapacity: Int {
        ShadowConstant.cascadeCount.rawValue * instanceSlotCapacity
    }

    // MARK: - Cascade uniforms (consumed by the scene pass)

    /// Direction the sun travels (sun -> scene), matching the scene pass's
    /// FrameUniforms.sunDirection source.
    var sunTravelDirection: SIMD3<Float> {
        sceneLighting?.directionalDirection ?? exteriorSunTravelDirection
    }

    /// This frame's cascade `index` world->light-clip matrix for FrameUniforms;
    /// identity pads slots past the produced cascade count.
    func shadowCascadeMatrix(_ index: Int) -> float4x4 {
        index < shadowCascades.count ? shadowCascades[index].viewProjection
            : matrix_identity_float4x4
    }

    /// Per-cascade far bounds packed for the shader, padded with the last real
    /// bound (mirrors ShadowCascadeMath.cascadeIndex padding).
    func shadowCascadeSplitBounds() -> SIMD4<Float> {
        let lastFar = shadowCascades.last?.splitFar ?? activeShadowDistance
        func far(_ index: Int) -> Float {
            index < shadowCascades.count ? shadowCascades[index].splitFar : lastFar
        }
        return SIMD4(far(0), far(1), far(2), lastFar)
    }

    /// Recovers the vertical fov + aspect the projection was built with — the
    /// cascades must fit the exact frustum the scene pass renders. Valid for
    /// MatrixMath.perspective (ys = 1/tan(fov/2), xs = ys/aspect).
    private static func fovAspect(from projection: float4x4) -> (fovY: Float, aspect: Float) {
        let ys = projection.columns.1.y
        let xs = projection.columns.0.x
        let fovY = ys > .ulpOfOne ? 2 * atanf(1 / ys) : MatrixMath.radians(fromDegrees: 65)
        let aspect = xs > .ulpOfOne ? ys / xs : 1
        return (fovY, aspect)
    }

    // MARK: - Pass encode

    /// Encodes the whole shadow pre-pass onto the open command buffer. Returns
    /// false only when a cascade encoder cannot be created (caller aborts the
    /// frame); an idle pass (shadows off / no casters) returns true having
    /// reset the per-frame shadow state so the scene pass shades unshadowed.
    /// Records its own CPU wall time in `lastShadowUpdateMS` every frame.
    public func encodeShadowPass(slot: Int, projection: float4x4) -> Bool {
        let started = DispatchTime.now().uptimeNanoseconds
        defer {
            lastShadowUpdateMS =
                Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        }
        // First encode step of the frame -> owns the shared per-frame reset.
        frameBonePrepared.removeAll(keepingCapacity: true)
        frameMorphPrepared.removeAll(keepingCapacity: true)
        shadowCascades = []
        shadowsActiveThisFrame = false
        lastShadowDrawStats = ShadowDrawStats()

        let plan = frameCascades(projection: projection)
        let cascades = plan.cascades
        updateRoomVisibility(viewProjection: projection * frameInput.view.viewMatrix())
        // The cull runs here, before any pass draws, for the camera and each cascade.
        encodeGPUCulling(
            slot: slot,
            viewProjections: [projection * frameInput.view.viewMatrix()]
                + cascades.map(\.viewProjection)
        )
        guard encodeAuxiliaryShadowViews(slot: slot, sunShadows: !cascades.isEmpty)
        else { return false }
        guard !cascades.isEmpty else { return true }

        var state = ShadowPassState(slot: slot, base: slot * shadowInstanceSlotCapacity)
        guard encodeCascades(plan, state: &state) else { return false }
        lastShadowDrawStats = state.stats
        shadowCascades = cascades
        shadowsActiveThisFrame = true
        return true
    }

    /// This frame's cascades; empty when shadows are off or nothing casts.
    private func frameCascades(projection: float4x4) -> ShadowCascadePlan {
        let none = ShadowCascadePlan(cascades: [], redraws: [])
        guard shadowRenders, frameInput.orthographicWidth == nil else {
            shadowCascadeReuse.reset()
            return none
        }
        let hasCasters = !frameDrawGroups.shadowOpaqueCasters.casters.isEmpty
            || !frameDrawGroups.shadowAlphaTestedCasters.casters.isEmpty
            || !scene.terrain.isEmpty
        guard hasCasters else {
            shadowCascadeReuse.reset()
            return none
        }
        let (fovY, aspect) = Self.fovAspect(from: projection)
        var request = ShadowCascadeRequest(
            cameraToWorld: frameInput.view.viewMatrix().inverse,
            fovYRadians: fovY,
            aspectRatio: aspect,
            nearPlane: Self.nearPlane,
            shadowDistance: activeShadowDistance,
            sunDirection: sunTravelDirection,
            cascadeCount: shadowCascadeCount,
            lambda: Self.shadowSplitLambda,
            shadowMapResolution: shadow.map.width,
            casterBackup: Self.shadowCasterBackup,
            residentBounds: residentCasterBounds()
        )
        request.farCascadeMargin = ShadowCascadeReuse.margin
        let fresh = ShadowCascadeMath.makeCascades(request)
        return shadowCascadeReuse.plan(request, fresh: fresh)
    }

    /// One depth encoder per drawn cascade; each renders the frustum-surviving
    /// casters into its array slice. A reused cascade keeps its slice as the
    /// last draw left it. Returns false if an encoder is unavailable.
    private func encodeCascades(
        _ plan: ShadowCascadePlan,
        state: inout ShadowPassState
    ) -> Bool {
        let lastDrawn = plan.redraws.lastIndex(of: true)
        for (index, cascade) in plan.cascades.enumerated() where plan.redraws[index] {
            guard let encoder = makeShadowEncoder(cascade: index) else { return false }
            encoder.label = "Shadow Cascade \(index)"
            configureShadowEncoder(encoder)
            let context = ShadowCascadeContext(
                cascade: cascade,
                frustum: Frustum(viewProjection: cascade.viewProjection),
                encoder: encoder,
                cullView: 1 + index
            )
            // The shadow lists, not the camera lists: a first-person player
            // is hidden from the eye and still casts (RendererPlayerBody).
            encodeCasterGroups(
                frameDrawGroups.shadowOpaqueCasters, list: .opaque, in: context, state: &state
            )
            encodeCasterGroups(
                frameDrawGroups.shadowAlphaTestedCasters, list: .alphaTested, in: context,
                state: &state
            )
            encodeShadowTerrain(in: context, state: &state)
            // MTL4 does not auto-track cross-encoder hazards: without a barrier
            // the scene pass may sample the shadow map before these depth
            // writes land (intermittent whole-frame shadow corruption). One
            // producer barrier on the last drawn cascade covers every prior cascade
            // encoder ("current and prior encoders"), so the scene pass's
            // fragment sampling waits for all shadow depth writes.
            if index == lastDrawn {
                encoder.barrier(
                    afterStages: .fragment,
                    beforeQueueStages: .fragment,
                    visibilityOptions: .device
                )
            }
            encoder.endEncoding()
            state.stats.cascadesRendered += 1
        }
        return true
    }

    /// The depth state, winding, bias, and sampler every shadow view draws with.
    func configureShadowEncoder(_ encoder: any MTL4RenderCommandEncoder) {
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment])
        encoder.setDepthStencilState(depthState)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setDepthBias(Self.shadowDepthBias, slopeScale: Self.shadowSlopeScale, clamp: 0)
        argumentTable.setSamplerState(
            sampler.gpuResourceID,
            index: SamplerIndex.trilinear.rawValue
        )
    }

    /// World-AABB union of every resident caster (opaque + alphaTested +
    /// terrain), used to clamp each cascade's caster backup. Only movable casters
    /// merge here; the rest was built with the scene. nil when any caster is
    /// unbounded (conservative: no clamp).
    private func residentCasterBounds() -> ModelBounds? {
        guard !shadowCasters.isUnbounded else { return nil }
        var result = shadowCasters.fixed
        for instance in shadowCasters.movable {
            guard let bounds = drawn(instance).bounds else { return nil }
            result = result.map { $0.union(bounds) } ?? bounds
        }
        return result
    }

    // MARK: - Caster culling + draw

    /// Per group: cull per instance against this cascade's frustum, append the
    /// survivors' transforms into the shadow instance ring, draw once with the
    /// surviving instanceCount. Pipeline switches lazily on caster kind.
    ///
    /// Only the caster indices are walked, and each group is read in place, so a
    /// view copies no group and looks at no group that casts no shadow.
    func encodeCasterGroups(
        _ casters: ShadowCasterList,
        list: GPUCullList,
        in context: ShadowCascadeContext,
        excluding: RenderLayer = [],
        state: inout ShadowPassState
    ) {
        let pass = CasterPass(list: list, context: context)
        var boundPipeline: ObjectIdentifier?
        // The same mask the scene pass uses. Hiding the statics while their
        // shadows still fell on the terrain would make the tool actively
        // misleading — the frame would show a shadow with no caster.
        let layers = effectiveRenderLayers.subtracting(excluding)
        for index in casters.casters where layers.contains(casters.groups[index].layer) {
            guard
                let visible = visibleCasters(
                    of: casters.groups[index], at: index, in: pass, state: &state
                )
            else { continue }
            let pipeline = shadowPipeline(
                group: casters.groups[index], alphaTested: pass.alphaTested,
                from: context.pipelines(of: shadow)
            )
            if boundPipeline != ObjectIdentifier(pipeline) {
                context.encoder.setRenderPipelineState(pipeline)
                boundPipeline = ObjectIdentifier(pipeline)
            }
            drawCasterGroup(casters.groups[index], visible, in: pass, state: &state)
        }
    }

    /// The group's surviving casters for this cascade, or nil when none survive.
    private func visibleCasters(
        of group: DrawGroup,
        at index: Int,
        in pass: CasterPass,
        state: inout ShadowPassState
    ) -> VisibleInstances? {
        let context = pass.context
        let visibility = context.cullView < 0 ? .cpu : gpuVisibility(
            of: index, in: pass.list, view: (context.cullView, context.frustum), slot: state.slot
        )
        switch visibility {
        case .skipped:
            return nil
        case let .drawn(visible):
            return visible
        case .cpu:
            let run = writeVisibleShadowInstances(of: group, in: context, state: &state)
            guard run.written > 0 else { return nil }
            return .packed(
                count: run.written,
                address: (state.rings?.instances ?? shadowInstanceBuffer).gpuAddress
                    + UInt64(run.byteOffset)
            )
        }
    }

    /// Writes the group's frustum-surviving instance transforms tightly packed
    /// from the running shadow instance cursor; returns the survivor count and
    /// the byte offset its draw binds the ring at. Total written per frame slot
    /// <= cascadeCount x scene.instanceCount <= ring capacity.
    private func writeVisibleShadowInstances(
        of group: DrawGroup,
        in context: ShadowCascadeContext,
        state: inout ShadowPassState
    ) -> (written: Int, byteOffset: Int) {
        let stride = MemoryLayout<InstanceTransform>.stride
        let base = state.base + state.instanceCursor
        let buffer = state.rings?.instances ?? shadowInstanceBuffer
        let room = if let rings = state.rings {
            rings.instanceLimit - state.instanceCursor
        } else {
            Int.max
        }
        var written = 0
        for placed in group.instances where written < room {
            // Same substitution the scene pass makes, so a moving body's shadow
            // travels with it (RendererDynamicPose.swift).
            let instance = drawn(placed)
            let outside = if let bounds = instance.bounds {
                !context.frustum.intersects(bounds)
            } else {
                false
            }
            if outside || skyStaticFade(of: instance) >= 1 || distanceFade(of: instance) == nil {
                state.stats.culledInstances += 1
                continue
            }
            var transform = InstanceTransform(
                modelMatrix: instance.modelMatrix,
                normalMatrix: instance.normalMatrix,
                instanceColor: SIMD4(1, 1, 1, 1),
                grassParameters: .zero
            )
            unsafe buffer.contents()
                .advanced(by: (base + written) * stride)
                .copyMemory(from: &transform, byteCount: MemoryLayout<InstanceTransform>.size)
            written += 1
        }
        state.instanceCursor += written
        state.stats.drawnInstances += written
        return (written, base * stride)
    }

    /// Binds the group's buffers/textures and emits one instanced draw for the
    /// surviving casters of this cascade.
    private func drawCasterGroup(
        _ group: DrawGroup,
        _ visible: VisibleInstances,
        in pass: CasterPass,
        state: inout ShadowPassState
    ) {
        let context = pass.context
        guard
            let uniformOffset = writeShadowDrawUniforms(
                state: state,
                lightViewProjection: context.cascade.viewProjection,
                caster: ShadowCaster(
                    cutout: group.material.shadowCutout, bones: group.treeBones,
                    trees: frameTrees
                )
            )
        else { return }
        state.drawCursor += 1
        state.stats.drawCalls += 1
        argumentTable.setAddress(
            group.mesh.vertexBuffer.gpuAddress,
            index: BufferIndex.vertices.rawValue
        )
        argumentTable.setAddress(
            (state.rings?.draws ?? shadowDrawUniformBuffer).gpuAddress + UInt64(uniformOffset),
            index: BufferIndex.drawUniforms.rawValue
        )
        argumentTable.setAddress(
            visible.address,
            index: BufferIndex.instanceTransforms.rawValue
        )
        if group.mesh.isSkinned {
            bindSkinningBuffers(for: group.mesh, slot: state.slot)
        }
        bindShadowMorph(group.faceMorph, slot: state.slot)
        if pass.alphaTested {
            argumentTable.setTexture(
                streamedBinding(group.material.diffuse),
                index: TextureIndex.diffuse.rawValue
            )
        }
        context.encoder.setCullMode(group.material.doubleSided ? .none : .back)
        context.encoder.drawInstances(of: group.mesh, visible)
    }

    func encodeShadowTerrain(
        in context: ShadowCascadeContext,
        state: inout ShadowPassState
    ) {
        guard effectiveRenderLayers.contains(.terrain) else { return }
        let encoder = context.encoder
        var pipelineBound = false
        for item in scene.terrain {
            if let bounds = item.bounds, !context.frustum.intersects(bounds) {
                state.stats.culledInstances += 1
                continue
            }
            if !pipelineBound {
                encoder.setRenderPipelineState(context.pipelines(of: shadow).terrain)
                pipelineBound = true
            }
            guard
                let uniformOffset = writeShadowDrawUniforms(
                    state: state,
                    lightViewProjection: context.cascade.viewProjection,
                    caster: ShadowCaster(
                        modelMatrix: item.modelMatrix, cutout: item.material.shadowCutout,
                        bones: .still, trees: frameTrees
                    )
                )
            else { return }
            state.drawCursor += 1
            state.stats.drawCalls += 1
            state.stats.drawnInstances += 1
            argumentTable.setAddress(
                item.mesh.vertexBuffer.gpuAddress,
                index: BufferIndex.vertices.rawValue
            )
            argumentTable.setAddress(
                (state.rings?.draws ?? shadowDrawUniformBuffer).gpuAddress
                    + UInt64(uniformOffset),
                index: BufferIndex.drawUniforms.rawValue
            )
            encoder.setCullMode(.back)
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle,
                indexCount: item.mesh.indexCount,
                indexType: .uint16,
                indexBuffer: item.mesh.indexBuffer.gpuAddress,
                indexBufferLength: item.mesh.indexBuffer.length
            )
        }
    }

    // MARK: - Shared binds

    /// Depth-only render pass targeting one cascade slice of the shadow array.
    func makeShadowEncoder(
        cascade: Int,
        keeping: Bool = false,
        target: any MTLTexture? = nil
    ) -> any MTL4RenderCommandEncoder? {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.depthAttachment.texture = target ?? shadow.map
        descriptor.depthAttachment.slice = cascade
        descriptor.depthAttachment.loadAction = keeping ? .load : .clear
        descriptor.depthAttachment.storeAction = .store
        descriptor.depthAttachment.clearDepth = 1
        return commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)
    }

    /// A cutout keeps its holes in the shadow, skinned or not.
    private func shadowPipeline(
        group: DrawGroup,
        alphaTested: Bool,
        from pipelines: ShadowPipelines
    ) -> any MTLRenderPipelineState {
        if group.faceMorph != nil {
            return alphaTested ? pipelines.morphedSkinnedAlphaTest : pipelines.morphedSkinned
        }
        if group.mesh.isSkinned {
            return alphaTested ? pipelines.skinnedAlphaTest : pipelines.skinned
        }
        return alphaTested ? pipelines.alphaTest : pipelines.staticCaster
    }

    /// Writes one ShadowDrawUniforms into the shadow draw ring at
    /// (slot, draw). Ring stride is ShadowConstantCascadeCount * the draw-slot
    /// capacity, so every cascade's draws for the frame fit without collision.
    /// Nil when an auxiliary view's ring is full; the draw is then skipped.
    private var frameTrees: ShadowCaster.FrameTrees {
        ShadowCaster.FrameTrees(
            clock: treeClock.seconds, camera: frameInput.view.position,
            detailPerUnit: treeDetailPerUnit
        )
    }

    private func writeShadowDrawUniforms(
        state: ShadowPassState,
        lightViewProjection: float4x4,
        caster: ShadowCaster
    ) -> Int? {
        let (slot, draw) = (state.slot, state.drawCursor)
        let buffer = state.rings?.draws ?? shadowDrawUniformBuffer
        let capacity = state.rings?.drawLimit ?? Self.shadowDrawCapacity(drawUniformSlotCapacity)
        guard draw < capacity else { return nil }
        let offset = Self.alignedDrawUniformsSize * (slot * capacity + draw)
        var uniforms = caster.uniforms(lightViewProjection: lightViewProjection)
        unsafe buffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<ShadowDrawUniforms>.size)
        return offset
    }
}

extension RenderMaterial {
    fileprivate var shadowCutout: ShadowCaster.Cutout {
        ShadowCaster.Cutout(
            uvOffset: uvOffset, uvScale: uvScale, alphaThreshold: alphaTestThreshold ?? 0
        )
    }
}

extension DrawGroup {
    /// The bone motion of a skinned tree; zero for any other group.
    var treeBones: TreeBoneUniforms {
        TreeMotion.boneUniforms(
            instances.first?.treeMotion,
            movingBones: mesh.bonePivotBuffer != nil && faceMorph == nil ? mesh.movingTreeBones : 0
        )
    }
}
