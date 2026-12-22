// A material object's saved properties: the last lighting shader property gives the overlay
// its look (docs/skyrim/formats/environment-shading.md#mato).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct NIFSavedLightingTests {
    private static func lighting(_ texture: String) -> Data {
        NIFFixture.file(blocks: [
            .init(
                "BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty(textureSetRef: 1)
            ),
            .init("BSShaderTextureSet", NIFFixture.bsShaderTextureSet(paths: [texture]))
        ])
    }

    private static let alpha = NIFFixture.file(blocks: [
        .init("NiAlphaProperty", NIFFixture.niAlphaProperty(flags: 0, threshold: 0))
    ])

    @Test func theLastLightingPropertyWins() throws {
        let saved = try NIFSavedLighting.last(in: [
            Self.lighting("textures\\first.dds"), Self.lighting("Textures\\Moss.dds"), Self.alpha
        ])
        #expect(saved?.material.diffuseTexture == "textures/moss.dds")
    }

    @Test func withoutALightingPropertyThereIsNoLook() throws {
        #expect(try NIFSavedLighting.last(in: []) == nil)
        #expect(try NIFSavedLighting.last(in: [Self.alpha]) == nil)
        let bare = NIFFixture.file(blocks: [
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ])
        #expect(try NIFSavedLighting.last(in: [bare]) != nil)
        #expect(try NIFSavedLighting.last(in: [bare])?.material.diffuseTexture == nil)
    }
}
