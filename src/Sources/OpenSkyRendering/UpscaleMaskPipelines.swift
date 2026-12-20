// The reactive mask's pipelines and the thin-feature hold's kernel, built once with the
// renderer. See docs/opensky/rendering/upscaling.md.

import Metal
import OpenSkyRenderResources
import OpenSkyShaderTypes

final class UpscaleMaskPipelines {
    /// Particles and ribbons drawn again into the reactive mask, keeping the largest cover.
    let reactiveParticles: any MTLRenderPipelineState
    let reactiveRibbons: any MTLRenderPipelineState
    /// A full-screen draw that passes where the stencil has the held-out bit.
    let reactiveHeldOut: any MTLRenderPipelineState
    let heldOutStencilTest: any MTLDepthStencilState
    /// Holds still, thin details after the temporal scaler, with its own binding table.
    let thinHold: any MTLComputePipelineState
    let thinHoldArguments: any MTL4ArgumentTable

    init(library: any MTLLibrary, compiler: PipelineCache) throws {
        let device = compiler.device
        func make(_ recipe: (vertex: String, fragment: String)) throws
            -> any MTLRenderPipelineState
        {
            try UpscalePipelineBuild.pipeline(
                recipe, layout: nil, format: (UpscalePipelineBuild.reactiveFormat, true),
                source: (library, compiler)
            )
        }
        reactiveParticles = try make(("particleVertex", "particleReactiveFragment"))
        reactiveRibbons = try make(("ribbonVertex", "particleReactiveFragment"))
        reactiveHeldOut = try make(("textureReadbackVertex", "heldOutReactiveFragment"))
        heldOutStencilTest = try Self.heldOutStencilTest(device: device)
        let function = MTL4LibraryFunctionDescriptor()
        function.library = library
        function.name = "thinFeatureHold"
        let hold = MTL4ComputePipelineDescriptor()
        hold.label = "thinFeatureHold"
        hold.computeFunctionDescriptor = function
        thinHold = try compiler.makeComputePipelineState(descriptor: hold)
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.motionUniforms.rawValue + 1
        table.maxTextureBindCount = ThinHoldTextureIndex.output.rawValue + 1
        thinHoldArguments = try device.makeArgumentTable(descriptor: table)
    }

    private static func heldOutStencilTest(
        device: any MTLDevice
    ) throws -> any MTLDepthStencilState {
        let stencil = MTLStencilDescriptor()
        stencil.stencilCompareFunction = .equal
        stencil.readMask = MaterialDepthStates.heldOutStencilBit
        stencil.writeMask = 0
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "HeldOutStencilTest"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        descriptor.frontFaceStencil = stencil
        descriptor.backFaceStencil = stencil
        guard let state = device.makeDepthStencilState(descriptor: descriptor) else {
            throw RendererError.depthStateAllocationFailed
        }
        return state
    }
}
