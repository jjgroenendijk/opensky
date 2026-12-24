// The renderer's half of the first-person arms, held outside the scene so a swap keeps
// them. The arms sit closer than the capsule radius, so they are drawn last into a
// compressed depth range `[0, FirstPersonCamera.depthSlice]`. That keeps
// self-occlusion without a second pass or depth clear (docs/skyrim/camera/first-person.md).

import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import simd

extension Renderer {
    /// Whether the arms are drawn to the camera this frame. First person only:
    /// fly and third person show the body instead.
    public var areFirstPersonArmsVisible: Bool {
        frameInput.rigs.visibility.drawsArms && effects.loadingCover == nil
    }

    /// Rebuilds `projectionMatrix` for the current mode, field of view, and
    /// drawable size. Called on resize and when the frame input's field of view
    /// changes, so the two cannot disagree.
    public func rebuildProjection() {
        if let width = frameInput.orthographicWidth, width > 0, drawableAspectRatio > 0 {
            let half = SIMD2(width, width / drawableAspectRatio) / 2
            projectionMatrix = MatrixMath.orthographic(OrthographicBounds(
                left: -half.x, right: half.x, bottom: -half.y, top: half.y,
                nearZ: Self.nearPlane, farZ: Self.farPlane
            ))
            return
        }
        projectionMatrix = MatrixMath.perspective(
            fovYRadians: frameInput.fovYRadians,
            aspectRatio: drawableAspectRatio,
            nearZ: clipPlanes.near,
            farZ: clipPlanes.far
        )
    }

    /// The whole target, with depth in the near slice.
    func setArmsViewport(on encoder: any MTL4RenderCommandEncoder, target: any MTLTexture) {
        encoder.setViewport(MTLViewport(
            originX: 0, originY: 0, width: Double(target.width), height: Double(target.height),
            znear: 0, zfar: Double(FirstPersonCamera.depthSlice)
        ))
    }

    /// Encodes the arms into the near depth slice, then restores the full
    /// viewport so everything encoded after them (the SWF layer, the dev UI)
    /// is unaffected.
    func encodeFirstPersonArms(
        descriptor: MTL4RenderPassDescriptor,
        state: inout ScenePassState
    ) {
        guard
            areFirstPersonArmsVisible,
            let rig = frameInput.rigs.arms,
            let target = descriptor.colorAttachments[0].texture
        else { return }
        let width = Double(target.width)
        let height = Double(target.height)
        setArmsViewport(on: state.encoder, target: target)
        state.materialDepth = .writes
        encode(
            groups: rig.render.opaque,
            pipelines: GroupPipelines(
                staticMesh: opaquePipeline, skinned: skinnedOpaquePipeline,
                morphedSkinned: morphedSkinnedOpaquePipeline
            ),
            state: &state
        )
        encode(
            groups: rig.render.alphaTested,
            pipelines: GroupPipelines(
                staticMesh: alphaTestPipeline, skinned: skinnedAlphaTestPipeline,
                morphedSkinned: morphedSkinnedAlphaTestPipeline
            ),
            state: &state
        )
        if let blood = effects.bloodyWeapons[.playerWeapon] {
            encodeWeaponBlood(groups: rig.render.alphaTested, strength: blood, state: &state)
        }
        endMaterialDrawState(state: &state)
        state.encoder.setViewport(MTLViewport(
            originX: 0, originY: 0, width: width, height: height, znear: 0, zfar: 1
        ))
    }
}
