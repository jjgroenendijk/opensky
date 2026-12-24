// What the draws of one scene encoder share and count.

public import Metal
import OpenSkyRenderCore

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
        /// The group that draws now has a lit material, so an invisible actor bends it.
        var drawsLitGroup = false
        /// The material of the group that draws now has the "no fade" flag.
        var groupNeverFades = false
        var refractedActors = RefractedActorDraw.leavesOut

        /// The same frame in a new encoder, with nothing bound yet.
        func continued(in encoder: any MTL4RenderCommandEncoder) -> Self {
            var next = Self(encoder: encoder, slot: slot, frustum: frustum)
            next.fillMode = fillMode
            next.drawCursor = drawCursor
            next.instanceCursor = instanceCursor
            next.stats = stats
            return next
        }
    }
}
