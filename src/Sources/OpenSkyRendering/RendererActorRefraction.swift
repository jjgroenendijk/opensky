// Invisible actors show as bent light: their lit shapes leave the normal draw, write the bend
// image, and the picture moves by it before the image-space pass
// (docs/skyrim/camera/actor-camera-fade.md#refraction).

import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// What a draw does with the shapes of a refracted actor.
enum RefractedActorDraw {
    /// The normal draws leave them out.
    case leavesOut
    /// The bend image draws nothing else.
    case bends
    /// The first-person arms bend too, without the distance fade.
    case bendsArms
    /// A membrane draws over them up to the end of the distance fade.
    case covers
}

extension Renderer {
    private var actorRefraction: ActorRefractionPass {
        imageSpacePass.actorRefraction
    }

    /// How much each refracted actor bends the light this frame, by its reference.
    public var actorRefractionStrengths: [UInt32: Float] {
        actorRefraction.actors.mapValues { $0.strength * $0.fade }
    }

    /// Reads the frame's refracted actors. A debug view draws them as any other actor.
    func collectRefractedActors() {
        guard !isRenderDebugActive, !frameInput.actorLooks.isEmpty else {
            actorRefraction.actors = [:]
            return
        }
        actorRefraction.actors = Dictionary(
            uniqueKeysWithValues: frameInput.actorLooks.compactMap { formID, look in
                look.refraction.map {
                    (formID, ActorBend(strength: $0, fade: refractionFade(of: formID)))
                }
            }
        )
    }

    /// By the distance to the centre of the sphere around the posed actor. An actor without a
    /// pose does not fade.
    private func refractionFade(of formID: UInt32) -> Float {
        let placements = scene.referencePlacements[formID]
            ?? frameInput.rigs.body?.render.referencePlacements[formID]
        guard let sphere = actorPoseBounds[formID], let built = placements else { return 1 }
        let placement = instanceDeltas[formID].map { $0 * built } ?? built
        let box = sphere.transformed(by: placement).box
        return sceneReferenceFades.actorRefractionFade(
            distance: simd_distance((box.min + box.max) / 2, frameInput.view.position),
            cameraFactor: ReferenceFadeDistances.cameraFactor(fovYRadians: frameInput.fovYRadians)
        )
    }

    /// Whether `state` draws `instance`, and the strength it writes into the bend image.
    func bending(
        of instance: DrawInstance, state: ScenePassState
    ) -> (draws: Bool, strength: Float?) {
        let bending = state.refractedActors == .bends || state.refractedActors == .bendsArms
        guard
            !actorRefraction.actors.isEmpty, state.drawsLitGroup,
            let bend = actorRefraction.actors[instance.referenceFormID]
        else { return (!bending, nil) }
        let fades = !state.groupNeverFades && state.refractedActors != .bendsArms
        let fade = fades ? bend.fade : 1
        switch state.refractedActors {
        case .leavesOut: return (false, nil)
        case .covers: return (fade > 0, nil)
        case .bends, .bendsArms:
            return (fade > 0 && fadeOut(of: instance) < 1, bend.strength * fade)
        }
    }

    /// The picture behind a refracted actor shows, so the actor's own motion does not count.
    func bends(_ instance: DrawInstance) -> Bool {
        actorRefraction.actors[instance.referenceFormID] != nil
    }

    /// True when a refracted actor is in the frame, so the pass must store its depth.
    func bendsActors() -> Bool {
        guard !actorRefraction.actors.isEmpty else { return false }
        return !bentGroups(of: frameDrawGroups.opaque).isEmpty
            || !bentGroups(of: frameDrawGroups.alphaTested).isEmpty
            || !bentGroups(of: bentArms).isEmpty
    }

    private var bentArms: [DrawGroup] {
        guard areFirstPersonArmsVisible, let arms = frameInput.rigs.arms?.render else {
            return []
        }
        return arms.opaque + arms.alphaTested
    }

    private func bentGroups(of groups: [DrawGroup]) -> [Int] {
        let actors = actorRefraction.actors
        let layers = effectiveRenderLayers
        return groups.indices.filter { index in
            layers.contains(groups[index].layer) && groups[index].isLitSurface
                && groups[index].instances.contains { actors[$0.referenceFormID] != nil }
        }
    }

    /// Draws the bend image and moves the picture. False when an encoder cannot be made; the
    /// frame is then dropped.
    func encodeActorRefraction(
        descriptor: MTL4RenderPassDescriptor, frameOffset: Int, state: inout ScenePassState
    ) -> Bool {
        guard bendsActors() else { return true }
        state.encoder.endEncoding()
        guard
            let target = descriptor.colorAttachments[0].texture,
            let image = actorRefraction.image(matching: target, residency: targetResidency),
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.bendDescriptor(after: descriptor, image: image)
            )
        else { return false }
        encoder.barrier(
            afterQueueStages: .fragment, beforeStages: [.vertex, .fragment],
            visibilityOptions: .device
        )
        bindScenePassFrameArguments(encoder: encoder, frameOffset: frameOffset)
        encoder.label = "Actor Bend"
        var pass = state.continued(in: encoder)
        pass.materialDepth = .readOnly
        encodeBend(groups: frameDrawGroups.opaque, as: .bends, state: &pass)
        encodeBend(groups: frameDrawGroups.alphaTested, as: .bends, state: &pass)
        setArmsViewport(on: encoder, target: target)
        encodeBend(groups: bentArms, as: .bendsArms, state: &pass)
        guard
            var bent = splitScenePass(
                descriptor: descriptor, state: pass, frameOffset: frameOffset,
                split: ScenePassSplit(copies: [
                    ScenePassCopy(source: target, target: \.refraction.copy, label: "Refraction")
                ])
            )
        else { return false }
        encodeBentPicture(image: image, state: &bent)
        state = bent
        return true
    }

    private func encodeBend(
        groups: [DrawGroup], as draw: RefractedActorDraw, state: inout ScenePassState
    ) {
        state.refractedActors = draw
        state.boundTextures = BoundTextures()
        var boundPipeline: ObjectIdentifier?
        // A group can draw here and in the scene, and the draw ring counts it once.
        for index in bentGroups(of: groups) where state.drawCursor < drawUniformSlotCapacity {
            encode(
                (groups[index], index), pipelines: actorRefraction.bend,
                boundPipeline: &boundPipeline, state: &state
            )
        }
    }

    private func encodeBentPicture(image: any MTLTexture, state: inout ScenePassState) {
        guard let copy = refraction.copy else { return }
        argumentTable.setTexture(copy.gpuResourceID, index: TextureIndex.sceneColor.rawValue)
        argumentTable.setTexture(image.gpuResourceID, index: TextureIndex.actorBend.rawValue)
        state.encoder.setTriangleFillMode(.fill)
        state.encoder.setRenderPipelineState(actorRefraction.picture)
        state.encoder.setDepthStencilState(uiResources.depthState)
        state.encoder.setCullMode(.none)
        state.encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        endMaterialDrawState(state: &state)
    }

    /// The bend image, cleared to "nothing moves", over the depth the scene stored.
    private static func bendDescriptor(
        after descriptor: MTL4RenderPassDescriptor, image: any MTLTexture
    ) -> MTL4RenderPassDescriptor {
        let bend = continuingDescriptor(after: descriptor)
        bend.colorAttachments[0].texture = image
        bend.colorAttachments[0].loadAction = .clear
        bend.colorAttachments[0].clearColor = MTLClearColor(red: 0.5, green: 0.5, blue: 0, alpha: 0)
        return bend
    }
}

extension DrawGroup {
    /// A shape with a lit material. A shape that refracts by its own material keeps its look.
    var isLitSurface: Bool {
        material.effect == nil && !drawsRefraction
    }
}
