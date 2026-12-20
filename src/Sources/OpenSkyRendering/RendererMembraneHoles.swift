@preconcurrency @unsafe import Metal
import OpenSkyRenderResources
import OpenSkyShaderTypes

/// The targets whose own meshes a membrane's holes texture cuts this frame. Each distinct
/// texture takes one of `slotCount` slots; the mesh shader reads the slot and the reference
/// from the instance (docs/skyrim/formats/effect-shaders.md, holes).
nonisolated struct MembraneHolesFrame {
    static let slotCount = 4

    struct Cut {
        let target: MembraneTarget
        let texture: String
        /// 0 to 1: a pixel whose holes green is below it is thrown away.
        let reference: Float
        let slot: Int
    }

    private(set) var cuts: [Cut] = []
    private(set) var textures: [String] = []

    var isEmpty: Bool { cuts.isEmpty }

    init() {}

    init(membranes: [MembraneDraw]) {
        for membrane in membranes {
            guard
                let path = membrane.holesTexture, membrane.alphaReference > 0,
                !membrane.target.isWeapon
            else { continue }
            let slot = textures.firstIndex(of: path) ?? textures.count
            guard slot < Self.slotCount else { continue }
            if slot == textures.count { textures.append(path) }
            cuts.append(Cut(
                target: membrane.target, texture: path, reference: membrane.alphaReference,
                slot: slot
            ))
        }
    }

    /// The (reference, slot + 1) each instance of `group` carries, or nil for an uncut one.
    @MainActor func cuts(group: DrawGroup, rigs: RenderRigs) -> (DrawInstance) -> SIMD2<Float>? {
        var byOwner: [UInt32: SIMD2<Float>] = [:]
        var player: SIMD2<Float>?
        for cut in cuts {
            let value = SIMD2(cut.reference, Float(cut.slot + 1))
            switch cut.target {
            case let .actor(owner): byOwner[owner] = byOwner[owner] ?? value
            case .player: player = player ?? value
            case .playerWeapon, .actorWeapon: break
            }
        }
        if
            let player, let body = rigs.body?.render,
            (body.opaque + body.alphaTested).contains(where: { $0.mesh === group.mesh })
        {
            return { _ in player }
        }
        guard group.layer == .actors, !byOwner.isEmpty else { return { _ in nil } }
        return { byOwner[$0.owner] }
    }
}

extension Renderer {
    /// Binds the holes textures, white in an unused slot, for the scene geometry.
    func bindMembraneHoles() {
        let holes = effects.holes
        for slot in 0 ..< MembraneHolesFrame.slotCount {
            let path = slot < holes.textures.count ? holes.textures[slot] : nil
            let texture = path.flatMap { effects.membraneTextures[$0] } ?? swf.whiteTexture
            argumentTable.setTexture(
                texture.gpuResourceID, index: TextureIndex.membraneHoles.rawValue + slot
            )
        }
    }
}
