// Scene swap and GPU ring management. The rings cover the streamed scene plus the
// player body, so both sizing callers live here.

public import Metal
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

// MARK: - Scene swap (cell streaming)

extension Renderer {
    /// Replaces the scene between frames; `camera` reseeds sun, ambient and the fly pose.
    /// Main thread only. In-flight frames may use the old scene, so its resources go on
    /// the retire list; the GPU is never blocked.
    public func setScene(_ newScene: RenderScene, camera newCamera: SceneCamera? = nil) throws {
        purgeRetiredResources()
        // Allocate every fallible buffer first, so a failure keeps the old scene. The new
        // rings must also cover the player body.
        let newDraw = try regrownDrawRing(
            for: newScene.drawCount + rigDrawCount + effects.scene.drawCount
        )
        let newInstance = try regrownInstanceRing(
            for: newScene.instanceCount + rigInstanceCount + effects.scene.instanceCount
        )
        // Old scene allocations retire as a whole; anything the new scene
        // shares is filtered out at purge time (live-set check), not here.
        var retiring = sceneAllocations
        // A swap after this frame's poses came would else draw every fallen body standing.
        let old = scene
        scene = newScene
        scene.ragdollPoses = old.ragdollPoses
        scene.severedHeadPoses = old.severedHeadPoses
        scene.swapCount = old.swapCount + 1
        // A kept far shadow map still shows the old scene's casters.
        shadowCascadeReuse.reset()
        if let newCamera {
            camera = newCamera
            if let frameDriver {
                frameDriver.didReplaceCamera(newCamera)
            } else {
                frameInput.view = FreeFlyCamera(framing: newCamera)
            }
        }
        if let newDraw {
            adoptDrawRing(newDraw, retiring: &retiring)
        }
        if let newInstance {
            adoptInstanceRing(newInstance, retiring: &retiring)
        }
        residencySet.addAllocations(sceneAllocations)
        residencySet.commit()
        // Frames < frameIndex are committed; the newest (frameIndex - 1) is the
        // last that can reference the old resources.
        retired.append(RetiredAllocations(
            lastFrameIndex: UInt64(frameIndex - 1),
            allocations: retiring
        ))
    }

    /// Grows the rings to fit `drawCount` groups and `instanceCount` instances. The
    /// player body calls it on attach, because the scene was sized without it.
    public func growRings(drawCount: Int, instanceCount: Int) throws {
        let newDraw = try regrownDrawRing(for: drawCount)
        let newInstance = try regrownInstanceRing(for: instanceCount)
        guard newDraw != nil || newInstance != nil else { return }
        var retiring: [any MTLAllocation] = []
        if let newDraw {
            adoptDrawRing(newDraw, retiring: &retiring)
        }
        if let newInstance {
            adoptInstanceRing(newInstance, retiring: &retiring)
        }
        residencySet.commit()
        retireAllocations(retiring)
    }

    /// Replacement draw-side rings (draw + point-light + shadow-draw), sized to
    /// the new draw count. nil when the current rings already fit.
    public struct DrawRingRegrow {
        public let draw: any MTLBuffer
        public let pointLight: any MTLBuffer
        public let shadowDraw: any MTLBuffer
        public let capacity: Int
    }

    /// Replacement instance-side rings (scene + shadow), sized to the new
    /// instance count. nil when the current rings already fit.
    public struct InstanceRingRegrow {
        public let instance: any MTLBuffer
        public let shadowInstance: any MTLBuffer
        public let capacity: Int
    }

    public func regrownDrawRing(for drawCount: Int) throws -> DrawRingRegrow? {
        guard drawCount > drawUniformSlotCapacity else { return nil }
        let capacity = Self.slotCapacity(for: drawCount)
        return try DrawRingRegrow(
            draw: GPUFactory.makeUniformBuffer(
                device: device,
                length: Self.alignedDrawUniformsSize * capacity * GPUFactory.maxFramesInFlight,
                label: "DrawUniforms"
            ),
            pointLight: GPUFactory.makeUniformBuffer(
                device: device,
                length: MemoryLayout<PointLightUniform>.stride
                    * LightingConstant.maxPointLights.rawValue
                    * capacity * GPUFactory.maxFramesInFlight,
                label: "PointLights"
            ),
            shadowDraw: GPUFactory.makeUniformBuffer(
                device: device,
                length: Self.alignedDrawUniformsSize
                    * Self.shadowDrawCapacity(capacity) * GPUFactory.maxFramesInFlight,
                label: "ShadowDrawUniforms"
            ),
            capacity: capacity
        )
    }

    public func regrownInstanceRing(for instanceCount: Int) throws -> InstanceRingRegrow? {
        guard instanceCount > instanceSlotCapacity else { return nil }
        let capacity = Self.slotCapacity(for: instanceCount)
        let length = MemoryLayout<InstanceTransform>.stride * capacity * GPUFactory
            .maxFramesInFlight
        return try InstanceRingRegrow(
            instance: GPUFactory.makeUniformBuffer(
                device: device, length: length, label: "InstanceTransforms"
            ),
            // Per-cascade caster runs need cascadeCount x the scene ring
            // (matches makeSceneRings sizing).
            shadowInstance: GPUFactory.makeUniformBuffer(
                device: device,
                length: length * ShadowConstant.cascadeCount.rawValue,
                label: "ShadowInstanceTransforms"
            ),
            capacity: capacity
        )
    }

    /// Swaps in the new draw-side rings, retiring the old ones (they may back
    /// in-flight frames) and adding the new ones to the residency set.
    public func adoptDrawRing(_ ring: DrawRingRegrow, retiring: inout [any MTLAllocation]) {
        retiring.append(drawUniformBuffer)
        retiring.append(pointLightBuffer)
        retiring.append(shadowDrawUniformBuffer)
        drawUniformBuffer = ring.draw
        pointLightBuffer = ring.pointLight
        shadowDrawUniformBuffer = ring.shadowDraw
        drawUniformSlotCapacity = ring.capacity
        residencySet.addAllocations([ring.draw, ring.pointLight, ring.shadowDraw])
    }

    public func adoptInstanceRing(_ ring: InstanceRingRegrow, retiring: inout [any MTLAllocation]) {
        retiring.append(instanceTransformBuffer)
        retiring.append(shadowInstanceBuffer)
        instanceTransformBuffer = ring.instance
        shadowInstanceBuffer = ring.shadowInstance
        instanceSlotCapacity = ring.capacity
        residencySet.addAllocations([ring.instance, ring.shadowInstance])
    }

    /// Queues allocations for deferred residency-set removal once the frames
    /// that may still reference them provably drain (used by setSWFMovie;
    /// setScene manages its own retire entry alongside the ring swap).
    public func retireAllocations(_ allocations: [any MTLAllocation]) {
        guard !allocations.isEmpty else { return }
        retired.append(RetiredAllocations(
            lastFrameIndex: UInt64(frameIndex - 1),
            allocations: allocations
        ))
    }

    /// Drops retire-list entries whose frames drained (`signaledValue >= tag`) from the
    /// residency set, skipping anything the current scene or rings still use. Called
    /// from draw(in:) and setScene.
    public func purgeRetiredResources() {
        guard !retired.isEmpty else { return }
        let drained = endFrameEvent.signaledValue
        var ready: [any MTLAllocation] = []
        var kept: [RetiredAllocations] = []
        // Plain loops: a closure in main-actor code pays an executor check per call.
        for entry in retired {
            if entry.lastFrameIndex <= drained {
                ready.append(contentsOf: entry.allocations)
            } else {
                kept.append(entry)
            }
        }
        retired = kept
        guard !ready.isEmpty else { return }
        var live = Set<ObjectIdentifier>()
        live.insertIdentifiers(of: sceneAllocations)
        live.insertIdentifiers(of: effects.scene.residencyAllocations)
        live.insertIdentifiers(of: effects.decalAllocations)
        live.insertIdentifiers(of: effects.membraneTextures.values.map { $0 as any MTLAllocation })
        live.insertIdentifiers(of: effects.particleAllocations)
        live.insertIdentifiers(of: effects.loadingCover?.residencyAllocations ?? [])
        live.insertIdentifiers(of: worldMapClouds?.scene?.residencyAllocations ?? [])
        live.formUnion(effects.menuScene.resident.keys)
        live.insertIdentifiers(of: effects.bookModel.allocations)
        live.insert(ObjectIdentifier(frameUniformBuffer))
        live.insert(ObjectIdentifier(drawUniformBuffer))
        live.insert(ObjectIdentifier(pointLightBuffer))
        live.insert(ObjectIdentifier(instanceTransformBuffer))
        live.insert(ObjectIdentifier(shadowDrawUniformBuffer))
        live.insert(ObjectIdentifier(shadowInstanceBuffer))
        live.insert(ObjectIdentifier(shadow.map))
        for case let movie? in [swf.movie, swf.overlay?.movie] {
            live.insertIdentifiers(of: movie.residencyAllocations)
        }
        live.insertIdentifiers(of: gpuCull.scene?.allocations ?? [])
        live.insertIdentifiers(of: upscale.targets?.allocations ?? [])
        if let motion = upscale.motionInstances {
            live.insert(ObjectIdentifier(motion))
        }
        // The player's rigs share meshes and textures with the cell's actors.
        for rig in frameInput.rigs.all {
            live.insertIdentifiers(of: rig.render.residencyAllocations)
        }
        // A drained A entry may share an allocation with undrained B. Keep that
        // allocation resident until every retired frame using it drains.
        for entry in retired {
            live.insertIdentifiers(of: entry.allocations)
        }
        var seen = Set<ObjectIdentifier>()
        var removable: [any MTLAllocation] = []
        for allocation in ready {
            let id = ObjectIdentifier(allocation)
            if !live.contains(id), seen.insert(id).inserted {
                removable.append(allocation)
            }
        }
        guard !removable.isEmpty else { return }
        residencySet.removeAllocations(removable)
        residencySet.commit()
    }
}

extension Set<ObjectIdentifier> {
    fileprivate mutating func insertIdentifiers(of allocations: [any MTLAllocation]) {
        for allocation in allocations {
            insert(ObjectIdentifier(allocation))
        }
    }
}
