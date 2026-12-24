// The pipelines and the bend image of the invisible actors' look
// (docs/skyrim/camera/actor-camera-fade.md#refraction).

import Metal
import OpenSkyRenderResources
import OpenSkyShaderTypes

/// How one actor bends the light behind it this frame.
struct ActorBend: Equatable {
    let strength: Float
    /// The distance fade: 1 near the camera, 0 past the end.
    var fade: Float = 1
}

final class ActorRefractionPass {
    /// 0.5 is exact in this format, so a flat surface does not move the picture.
    static let bendFormat = MTLPixelFormat.rgba16Float

    /// Writes an actor's shapes into the bend image.
    let bend: Renderer.GroupPipelines
    /// Moves the picture by the bend image.
    let picture: any MTLRenderPipelineState
    /// The refracted actors of this frame, by their reference.
    var actors: [UInt32: ActorBend] = [:]
    private var bendImage: (any MTLTexture)?

    init(library: any MTLLibrary, compiler: PipelineCache, pixelFormat: MTLPixelFormat) throws {
        func pipeline(
            _ vertex: String, _ fragment: String, layout: MTLVertexDescriptor?,
            format: MTLPixelFormat
        ) throws -> any MTLRenderPipelineState {
            func function(_ name: String) -> MTL4LibraryFunctionDescriptor {
                let function = MTL4LibraryFunctionDescriptor()
                function.library = library
                function.name = name
                return function
            }
            let descriptor = MTL4RenderPipelineDescriptor()
            descriptor.label = fragment
            descriptor.vertexFunctionDescriptor = function(vertex)
            descriptor.fragmentFunctionDescriptor = function(fragment)
            descriptor.vertexDescriptor = layout
            descriptor.colorAttachments[0].pixelFormat = format
            return try compiler.makeRenderPipelineState(descriptor: descriptor)
        }
        func bending(
            _ vertex: String, _ layout: MTLVertexDescriptor
        ) throws -> any MTLRenderPipelineState {
            try pipeline(vertex, "actorBendFragment", layout: layout, format: Self.bendFormat)
        }
        bend = try Renderer.GroupPipelines(
            staticMesh: bending("staticMeshVertex", StaticVertexLayout.vertexDescriptor()),
            skinned: bending("skinnedMeshVertex", SkinVertexLayout.vertexDescriptor()),
            morphedSkinned: bending(
                "morphedSkinnedMeshVertex", MorphVertexLayout.vertexDescriptor()
            )
        )
        picture = try pipeline(
            "skyVertex", "actorBentPictureFragment", layout: nil, format: pixelFormat
        )
    }

    /// The bend image the size of `target`; nil when it cannot be made.
    func image(matching target: any MTLTexture, residency: TargetResidency) -> (any MTLTexture)? {
        if let bendImage, bendImage.width == target.width, bendImage.height == target.height {
            return bendImage
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.bendFormat, width: target.width, height: target.height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let made = target.device.makeTexture(descriptor: descriptor) else { return nil }
        made.label = "ActorBend"
        residency.replace(bendImage.map { [$0] } ?? [], with: [made])
        bendImage = made
        return made
    }
}
