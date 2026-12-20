// An assembled head hands each part its hair colour, the skin tone, and its solid
// tint flag. See docs/skyrim/actors/head-part-assembly.md.

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Synchronization
import Testing

nonisolated private final class TintRecordingAssets: ActorAssetProvider, Sendable {
    let tints = Mutex<[HeadPartTints]>([])

    func loadActorSkeleton(path: String) -> Result<String, ActorAssetFailure> {
        .success(path)
    }

    func loadActorModel(path: String, skeleton _: String?) -> Result<String, ActorAssetFailure> {
        .success(path)
    }

    func loadActorAttachment(
        path: String, bone _: String, skeleton _: String?
    ) -> Result<String, ActorAssetFailure> {
        .success(path)
    }

    func loadActorHeadPart(
        path: String,
        look: (textures: HeadPartTextures, tints: HeadPartTints),
        skeleton _: String?,
        keeping _: DismemberCut?
    ) -> Result<String, ActorAssetFailure> {
        tints.withLock { $0.append(look.tints) }
        return .success(path)
    }
}

struct ActorHeadPartTintTests {
    @Test func eachHeadPartGetsItsHairColourAndItsSolidFlag() throws {
        var visual = try makeResolver().resolve(appearance: appearance(headParts: []))
        var scar = ResolvedHeadPart(
            formID: FormID(0x10), editorID: "Scar", partType: .scar, origin: .npcOverride,
            modelPath: "scar.nif", diffuseTexture: nil, normalTexture: nil,
            tint: SIMD3(2, 0, 0)
        )
        scar.usesSolidTint = true
        visual.headSource = .assembled
        visual.headParts = HeadPartSet(parts: [scar], misses: [])
        let assets = TintRecordingAssets()
        _ = ActorAssembler(provider: assets)
            .assemble(actor: FormID(0x9000), transform: matrix_identity_float4x4, visual: visual)
        #expect(assets.tints.withLock { $0 } == [
            HeadPartTints(hair: SIMD3(2, 0, 0), skin: visual.appearance.skinTone, solid: true)
        ])
    }
}
