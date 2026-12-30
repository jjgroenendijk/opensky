// The motion vectors of one frame: last frame's place of each pixel minus this frame's, in
// texture units, without the jitter. The temporal scaler, the ambient occlusion, and the
// post effects with a history read them (docs/skyrim/rendering/temporal-aa.md#motion-vectors).

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// One instance of a moving draw group, so last frame's matrix can be found again.
struct MotionKey: Hashable {
    let mesh: ObjectIdentifier
    let instance: UInt32
}

/// What this frame's motion passes draw into and with.
struct MotionFrame {
    let target: any MTLTexture
    /// The matrix the scene's depth was drawn with.
    let jitteredViewProjection: float4x4
    let viewProjection: float4x4
    /// False when no motion was drawn last frame, so nothing counts as moving.
    let holdsLastFrame: Bool
    /// The temporal scaler starts its history over.
    let resetsHistory: Bool
}

/// The renderer's motion vectors and what they keep from last frame.
public struct MotionState {
    /// Off leaves moving objects and wind-moved vertices with camera motion only, so a test
    /// can see those passes work.
    var objectMotionEnabled = true
    /// This frame's passes; nil when nothing reads motion.
    var frame: MotionFrame?
    /// The GPU address of this frame's uniforms, once the world's motion is drawn.
    var uniforms: UInt64?
    var drewArms = false
    /// The target when the temporal scaler brings none.
    var ownTarget: (any MTLTexture)?
    var windDraws: [WindMotionDraw] = []
    var grassDraws: [GrassMotionDraw] = []
    var instances: (any MTLBuffer)?
    var instanceCapacity = 0
    var instanceCursor = 0
    var models: [MotionKey: float4x4] = [:]

    var lastFrame: Int?
    var previousViewProjection: float4x4?
    var previousModels: [MotionKey: float4x4] = [:]
    var previousBonePrepared: Set<ObjectIdentifier> = []
    var previousWindClock: WindMotionClock?

    /// This frame's matrices become last frame's; the old storage is used again.
    mutating func keepModels() {
        swap(&previousModels, &models)
    }

    var allocations: [any MTLAllocation] {
        var held: [any MTLAllocation] = []
        if let ownTarget { held.append(ownTarget) }
        if let instances { held.append(instances) }
        return held
    }
}

extension Renderer {
    /// Decides whether this frame draws motion, before the scene records its wind draws.
    func beginMotionFrame(
        upscale upscaled: UpscaleFrame?, scene: MTL4RenderPassDescriptor,
        viewProjection: float4x4, post: PostEffectUniforms?
    ) {
        motion.windDraws.removeAll(keepingCapacity: true)
        motion.grassDraws.removeAll(keepingCapacity: true)
        motion.models.removeAll(keepingCapacity: true)
        (motion.frame, motion.uniforms, motion.drewArms) = (nil, nil, false)
        motion.instanceCursor = 0
        let readers = UInt32(PostEffectFlag.indirectLight.rawValue)
            | UInt32(PostEffectFlag.volumetricLight.rawValue)
        let isRead = imageSpacePass.occlusion.runs || (post?.effects ?? 0) & readers != 0
        guard
            let target = upscaled?.targets.motion
            ?? (isRead ? ownMotionTarget(matching: scene.colorAttachments[0].texture) : nil)
        else { return }
        motion.frame = MotionFrame(
            target: target,
            jitteredViewProjection: upscaled?.jitteredViewProjection ?? viewProjection,
            viewProjection: viewProjection,
            holdsLastFrame: motion.lastFrame == frameIndex - 1,
            resetsHistory: upscaled?.reset ?? false
        )
    }

    private func ownMotionTarget(matching scene: (any MTLTexture)?) -> (any MTLTexture)? {
        guard let scene else { return nil }
        if
            let target = motion.ownTarget, target.width == scene.width,
            target.height == scene.height
        {
            return target
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: UpscaleResources.motionFormat, width: scene.width, height: scene.height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let target = device.makeTexture(descriptor: descriptor) else { return nil }
        target.label = "SceneMotion"
        targetResidency.replace(motion.ownTarget.map { [$0] } ?? [], with: [target])
        motion.ownTarget = target
        return target
    }

    /// Draws the motion of the world, once a frame, between two render encoders. The frame's
    /// readers call it at the first place they need it. False when an encoder failed.
    func encodeWorldMotion(sceneDepth: any MTLTexture, state: ScenePassState) -> Bool {
        guard let frame = motion.frame, motion.uniforms == nil else { return true }
        let uniforms = writeMotionUniforms(frame, slot: state.slot)
        motion.uniforms = uniforms
        return encodeCameraMotion(frame, sceneDepth: sceneDepth, uniforms: uniforms)
            && encodeObjectMotion(
                frame, sceneDepth: sceneDepth, slot: state.slot,
                groups: [frameDrawGroups.opaque, frameDrawGroups.alphaTested]
            )
            && encodeWindMotion(frame, sceneDepth: sceneDepth, state: state, uniforms: uniforms)
    }

    /// Draws the world's motion if it is still missing, then the first-person arms over it.
    /// The arms draw late in the scene, so the ambient occlusion never sees them.
    func encodeRestOfMotion(sceneDepth: any MTLTexture, state: ScenePassState) -> Bool {
        guard encodeWorldMotion(sceneDepth: sceneDepth, state: state) else { return false }
        guard let frame = motion.frame, !motion.drewArms else { return true }
        motion.drewArms = true
        guard areFirstPersonArmsVisible, let arms = frameInput.rigs.arms?.render else {
            return true
        }
        return encodeObjectMotion(
            frame, sceneDepth: sceneDepth, slot: state.slot,
            groups: [arms.opaque, arms.alphaTested], isArms: true
        )
    }

    /// Keeps what next frame's motion compares with.
    func finishMotionFrame() {
        guard let frame = motion.frame, motion.uniforms != nil else { return }
        motion.lastFrame = frameIndex
        motion.previousViewProjection = frame.viewProjection
        motion.keepModels()
        motion.previousBonePrepared = frameBonePrepared
        motion.previousWindClock = currentWindClock
    }
}
