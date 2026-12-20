// The image-based lens flare, in compute between the scene copy and the composite:
// the frame's brightest pixels go down to two narrow targets, each is blurred into
// streaks, and their sum is what the composite adds to the frame
// (docs/skyrim/rendering/game-screen-effects.md#image-based-lens-flare).

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes

final class ImageFlarePass {
    /// The targets of one frame size. A pair swaps each frame, so the other one of the
    /// pair holds last frame's value.
    private struct Targets {
        let layout: ImageFlareLayout
        let quarter: [any MTLTexture]
        let threshold: any MTLTexture
        let nearWidth: [any MTLTexture]
        let lateral: any MTLTexture
        let farWidth: [any MTLTexture]
        let nearBlur: [any MTLTexture]
        let farBlur: [any MTLTexture]

        var all: [any MTLTexture] {
            quarter + nearWidth + farWidth + nearBlur + farBlur + [threshold, lateral]
        }
    }

    private let kernels: [ImageFlareStep: any MTLComputePipelineState]
    private let argumentTable: any MTL4ArgumentTable
    private var targets: Targets?
    private var current = 0
    private var lastFrame: Int?
    /// What the composite adds to the frame, at the near chain's size.
    private(set) var result: (any MTLTexture)?

    init(library: any MTLLibrary, compiler: PipelineCache) throws {
        var kernels: [ImageFlareStep: any MTLComputePipelineState] = [:]
        for step in ImageFlareStep.allCases {
            let function = MTL4LibraryFunctionDescriptor()
            function.name = step.kernel
            function.library = library
            let descriptor = MTL4ComputePipelineDescriptor()
            descriptor.computeFunctionDescriptor = function
            descriptor.label = step.kernel
            kernels[step] = try compiler.makeComputePipelineState(descriptor: descriptor)
        }
        self.kernels = kernels
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.postEffectUniforms.rawValue + 1
        table.maxTextureBindCount = PostComputeTextureIndex.output.rawValue + 1
        argumentTable = try compiler.device.makeArgumentTable(descriptor: table)
    }

    /// Whether last frame's pass is in the history; false after a resize or a gap.
    func historyHolds(frame: Int) -> Bool {
        lastFrame == frame - 1 && targets != nil
    }

    /// Makes the targets match `scene`. False when a texture cannot be made.
    func prepare(matching scene: any MTLTexture, residency: TargetResidency) -> Bool {
        let layout = ImageFlareLayout(width: scene.width, height: scene.height)
        if targets?.layout == layout {
            return true
        }
        let device = scene.device
        func make(_ size: ImageFlareLayout.Size, _ label: String, count: Int) -> [any MTLTexture]? {
            let made = (0 ..< count).compactMap { index in
                Self.target(device, size, label: "ImageFlare\(label)\(index)")
            }
            return made.count == count ? made : nil
        }
        guard
            let quarter = make(layout.quarter, "Quarter", count: 2),
            let threshold = make(layout.quarter, "Threshold", count: 1),
            let nearWidth = make(layout.near, "NearWidth", count: 2),
            let lateral = make(layout.near, "Lateral", count: 1),
            let farWidth = make(layout.far, "FarWidth", count: 2),
            let nearBlur = make(layout.near, "NearBlur", count: 2),
            let farBlur = make(layout.far, "FarBlur", count: 2)
        else { return false }
        let made = Targets(
            layout: layout, quarter: quarter, threshold: threshold[0], nearWidth: nearWidth,
            lateral: lateral[0], farWidth: farWidth, nearBlur: nearBlur, farBlur: farBlur
        )
        residency.replace(targets?.all ?? [], with: made.all)
        targets = made
        lastFrame = nil
        result = nil
        return true
    }

    private static func target(
        _ device: any MTLDevice, _ size: ImageFlareLayout.Size, label: String
    ) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: size.width, height: size.height, mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }

    /// Encodes every pass for `frame`, from the scene copy to `result`.
    func encode(
        _ encoder: any MTL4ComputeCommandEncoder, uniforms: UInt64, scene: any MTLTexture,
        frame: Int
    ) {
        guard let targets else { return }
        encoder.setArgumentTable(argumentTable)
        argumentTable.setAddress(uniforms, index: BufferIndex.postEffectUniforms.rawValue)
        let now = current
        let last = 1 - current
        run(.quarter, encoder, from: scene, other: targets.quarter[last], to: targets.quarter[now])
        run(.threshold, encoder, from: targets.quarter[now], to: targets.threshold)
        run(
            .nearWidth, encoder, from: targets.threshold, other: targets.nearWidth[last],
            to: targets.nearWidth[now]
        )
        run(.lateral, encoder, from: targets.nearWidth[now], to: targets.lateral)
        run(
            .farWidth, encoder, from: targets.lateral, other: targets.farWidth[last],
            to: targets.farWidth[now]
        )
        let near = blur(encoder, from: targets.lateral, through: targets.nearBlur, far: false)
        let far = blur(encoder, from: targets.farWidth[now], through: targets.farBlur, far: true)
        // The near chain's last pass wrote its second target, so the first one is free.
        run(.combine, encoder, from: near, other: far, to: targets.nearBlur[0])
        result = targets.nearBlur[0]
        current = last
        lastFrame = frame
    }

    /// Runs one chain's blur rounds between its two targets; returns the last one written.
    private func blur(
        _ encoder: any MTL4ComputeCommandEncoder, from source: any MTLTexture,
        through pair: [any MTLTexture], far: Bool
    ) -> any MTLTexture {
        var input = source
        for (index, step) in ImageFlareLayout.blurOrder(far: far).enumerated() {
            let output = pair[index % 2]
            run(step, encoder, from: input, to: output)
            input = output
        }
        return input
    }

    /// One pass over every texel of `output`; a barrier keeps the next pass behind it.
    private func run(
        _ step: ImageFlareStep, _ encoder: any MTL4ComputeCommandEncoder,
        from source: any MTLTexture, other: (any MTLTexture)? = nil, to output: any MTLTexture
    ) {
        guard let kernel = kernels[step] else { return }
        argumentTable.setTexture(
            source.gpuResourceID,
            index: PostComputeTextureIndex.source.rawValue
        )
        argumentTable.setTexture(
            (other ?? source).gpuResourceID, index: PostComputeTextureIndex.history.rawValue
        )
        argumentTable.setTexture(
            output.gpuResourceID,
            index: PostComputeTextureIndex.output.rawValue
        )
        encoder.setComputePipelineState(kernel)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: output.width, height: output.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.barrier(
            afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
    }
}
