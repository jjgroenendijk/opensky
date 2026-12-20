// Builds the upscaler's render pipelines, which the upscale resources and the reactive mask
// pipelines both use. See docs/opensky/rendering/upscaling.md.

import Metal
import OpenSkyRenderResources

enum UpscalePipelineBuild {
    /// The reactive mask's pixel format.
    nonisolated static let reactiveFormat = MTLPixelFormat.r8Unorm

    static func pipeline(
        _ recipe: (vertex: String, fragment: String),
        layout: MTLVertexDescriptor?,
        format: (pixels: MTLPixelFormat, keepsLargest: Bool),
        source: (library: any MTLLibrary, compiler: PipelineCache)
    ) throws -> any MTLRenderPipelineState {
        let vertex = MTL4LibraryFunctionDescriptor()
        vertex.library = source.library
        vertex.name = recipe.vertex
        let fragment = MTL4LibraryFunctionDescriptor()
        fragment.library = source.library
        fragment.name = recipe.fragment
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = recipe.fragment
        descriptor.vertexFunctionDescriptor = vertex
        descriptor.fragmentFunctionDescriptor = fragment
        descriptor.vertexDescriptor = layout
        descriptor.colorAttachments[0].pixelFormat = format.pixels
        if format.keepsLargest, let color = descriptor.colorAttachments[0] {
            color.blendingState = .enabled
            color.rgbBlendOperation = .max
            color.alphaBlendOperation = .max
        }
        return try source.compiler.makeRenderPipelineState(descriptor: descriptor)
    }
}
