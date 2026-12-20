// A material's own depth test, depth write, and decal bias, from its shader flags.
// The scene lists set them per group while the frame honours them
// (docs/skyrim/formats/nif-materials.md, "Draw state").

@preconcurrency @unsafe import Metal
import OpenSkyFormatsCore
import OpenSkyRenderResources
import OpenSkyShaderTypes

/// Whether the list that draws may write depth at all. The blended list may not.
enum MaterialDepthMode: Sendable {
    case writes
    case readOnly
}

/// The stencil bit a draw sets in the scene pass.
enum StencilMark: Int, CaseIterable, Sendable {
    case none
    /// Keeps skin decals on the body.
    case skin
    /// Water and blended surfaces change without motion vectors, so the thin-feature hold
    /// after the temporal scaler leaves their pixels alone.
    case heldOut

    var bit: UInt32 {
        switch self {
        case .none: 0
        case .skin: MaterialDepthStates.skinStencilBit
        case .heldOut: MaterialDepthStates.heldOutStencilBit
        }
    }
}

/// One depth state per test, write, and stencil mark, all with the scene's `.less` compare.
struct MaterialDepthStates: Sendable {
    static let skinStencilBit = UInt32(StencilBit.skin.rawValue)
    static let heldOutStencilBit = UInt32(StencilBit.heldOut.rawValue)
    /// Each marking state writes only its own bit, so one reference serves them all.
    static let stencilReference = skinStencilBit | heldOutStencilBit

    private let states: [any MTLDepthStencilState]

    init(device: any MTLDevice) throws {
        states = try StencilMark.allCases.flatMap { mark in
            try [false, true].flatMap { test in
                try [false, true].map { write in
                    try Self.make(device: device, test: test, write: write, mark: mark)
                }
            }
        }
    }

    private static func make(
        device: any MTLDevice,
        test: Bool,
        write: Bool,
        mark: StencilMark
    ) throws -> any MTLDepthStencilState {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "MaterialDepth test \(test) write \(write) mark \(mark)"
        descriptor.depthCompareFunction = test ? .less : .always
        descriptor.isDepthWriteEnabled = write
        markStencil(descriptor, with: mark)
        guard let state = device.makeDepthStencilState(descriptor: descriptor) else {
            throw RendererError.depthStateAllocationFailed
        }
        return state
    }

    /// Sets `mark`'s bit on every drawn pixel; `.none` leaves the stencil alone.
    static func markStencil(_ descriptor: MTLDepthStencilDescriptor, with mark: StencilMark) {
        guard mark != .none else { return }
        let stencil = MTLStencilDescriptor()
        stencil.stencilCompareFunction = .always
        stencil.depthStencilPassOperation = .replace
        stencil.writeMask = mark.bit
        descriptor.frontFaceStencil = stencil
        descriptor.backFaceStencil = stencil
    }

    func state(test: Bool, write: Bool, mark: StencilMark = .none) -> any MTLDepthStencilState {
        states[mark.rawValue * 4 + (test ? 2 : 0) + (write ? 1 : 0)]
    }
}

extension Renderer {
    /// The decal pass uses the same pull toward the eye.
    static let decalDepthBias: (constant: Float, slope: Float) = (-1, -1)

    /// A skinned mesh that writes depth marks its pixels for the skin decals.
    func applyDrawState(
        of material: RenderMaterial,
        mode: MaterialDepthMode,
        skinned: Bool,
        state: ScenePassState
    ) {
        let honoured = shadingTerms.contains(.materialDrawState)
        let flags = honoured ? material.drawState : .standard
        let write = flags.depthWrite && mode == .writes
        let mark: StencilMark = skinned && write ? .skin : mode == .readOnly ? .heldOut : .none
        if mark != .none {
            state.encoder.setStencilReferenceValue(MaterialDepthStates.stencilReference)
        }
        state.encoder.setDepthStencilState(
            materialDepthStates.state(test: flags.depthTest, write: write, mark: mark)
        )
        let bias = flags.decal ? Self.decalDepthBias : (constant: 0, slope: 0)
        state.encoder.setDepthBias(bias.constant, slopeScale: bias.slope, clamp: 0)
    }

    /// Back to the scene depth state and no bias, once a list has drawn.
    func endMaterialDrawState(state: inout ScenePassState) {
        state.materialDepth = nil
        state.encoder.setDepthStencilState(depthState)
        state.encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
    }
}
