// Opaque groups that hide everything behind each of their pixels draw with a pipeline that
// cannot drop one. The GPU then shades only the nearest surface of a pixel. See
// docs/opensky/rendering/scene-drawing.md#solid-surfaces.

public import Metal
import MetalKit
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// The opaque pipelines without `discard_fragment`.
nonisolated public struct SolidPipelines: Sendable {
    let staticMesh: any MTLRenderPipelineState
    /// Static meshes with ordinary shading terms only.
    let plain: any MTLRenderPipelineState
    let skinned: any MTLRenderPipelineState
    let morphedSkinned: any MTLRenderPipelineState

    @MainActor
    init(library: any MTLLibrary, compiler: PipelineCache, view: MTKView) throws {
        func make(
            skinned: Bool, morphed: Bool, plain: Bool = false
        ) throws -> any MTLRenderPipelineState {
            var variant = MeshPipelineVariant(alphaTest: false, skinned: skinned, morphed: morphed)
            variant.solid = true
            variant.plain = plain
            return try Renderer.makeMeshPipeline(
                variant, library: library, compiler: compiler, view: view
            )
        }
        staticMesh = try make(skinned: false, morphed: false)
        plain = try make(skinned: false, morphed: false, plain: true)
        skinned = try make(skinned: true, morphed: false)
        morphedSkinned = try make(skinned: true, morphed: true)
    }

    func pipeline(for group: DrawGroup, isPlain: Bool) -> any MTLRenderPipelineState {
        group.faceMorph != nil ? morphedSkinned
            : (group.mesh.isSkinned ? skinned : (isPlain ? plain : staticMesh))
    }
}

extension Renderer {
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
}

/// The smallest fragment a material's uniforms allow.
nonisolated enum SurfaceClass {
    case any
    case solid
    case plain
}

/// Which materials and instances never drop a pixel in the opaque pass.
nonisolated enum SolidSurfaceRule {
    /// The uniforms, not the material, because switches in the settings change them.
    static func allows(_ uniforms: DrawUniforms) -> Bool {
        let terms = UInt32(ShadingTerm.screenDoor.rawValue | ShadingTerm.refraction.rawValue)
        let isOverlay = UInt32(uniforms.projectedParameters.w) & 3 == 3
        return uniforms.effectFlags == 0 && uniforms.additiveBlend == 0
            && uniforms.materialFlags & terms == 0 && !isOverlay
    }

    /// No projected material, no actor light, and only the terms of the small fragment.
    static func isPlain(_ uniforms: DrawUniforms) -> Bool {
        uniforms.materialFlags & ~UInt32(ShadingTermSet.plain.rawValue) == 0
            && uniforms.projectedParameters.w == 0
            && uniforms.layerCategory != UInt32(RenderLayerBit.actors.rawValue)
    }

    static func surfaceClass(_ uniforms: DrawUniforms) -> SurfaceClass {
        guard allows(uniforms) else { return .any }
        return isPlain(uniforms) ? .plain : .solid
    }

    /// No membrane cuts it, and it is not fading.
    static func allows(_ instance: InstanceTransform) -> Bool {
        instance.grassParameters.w <= 0 && instance.grassParameters.y <= 0.5
    }
}

/// Whether every instance of a GPU-culled group is whole. The kernel steps the fades on the
/// GPU, so this follows the slowest fade an instance of the group can still have.
nonisolated struct GroupFadeBound {
    private var nearest: Float?
    private var distances: ReferenceFadeDistances?
    private var amount: Float = 1

    var isWhole: Bool {
        amount <= 0
    }

    /// `shapes` are the category and the bound radius of each instance, asked for only
    /// when the fade distances change.
    mutating func advance(
        _ fade: CullFade, bounds: ModelBounds?,
        shapes: () -> ArraySlice<(category: ReferenceFadeCategory, radius: Float)>
    ) {
        if distances != fade.distances {
            distances = fade.distances
            nearest = shapes().compactMap {
                fade.distances.band($0.category, radius: $0.radius)?.lowerBound
            }.min()
        }
        guard let nearest else {
            amount = 0
            return
        }
        guard let bounds else {
            amount = 1
            return
        }
        let reach = simd_max(
            simd_abs(fade.viewer - bounds.min), simd_abs(fade.viewer - bounds.max)
        )
        guard simd_length(reach) * fade.cameraFactor <= nearest else {
            amount = 1
            return
        }
        amount -= min(
            max(fade.seconds, 0) / ReferenceFadeState.fadeInSeconds, ReferenceFadeState.largestStep
        )
    }
}
