// The files a cell warm-up asks for, from synthetic model records
// (docs/formats/records.md#model-texture-hashes).

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

struct CellWarmupPlanTests {
    private typealias Fixture = ESMFixture

    private static let wall = "textures\\walls\\stone.dds"
    private static let wallNormal = "textures\\walls\\stone_n.dds"
    private static let moss = "textures\\plants\\moss.dds"
    private static let archive = [wall, wallNormal, moss]

    private static func path(_ id: ArchiveResourceID) -> String? {
        archive.first { ArchiveResourceID(path: $0) == id }
    }

    private static func hashes(_ paths: [String], addons: [UInt32] = []) -> Data {
        let triples = paths.map(ArchiveResourceID.init(path:)).reduce(Data()) {
            $0 + Fixture.u32($1.file, $1.fileExtension, $1.folder)
        }
        return Fixture.u32(2, UInt32(paths.count), UInt32(addons.count)) + triples
            + addons.reduce(Data()) { $0 + Fixture.u32($1) }
    }

    private static func model(
        _ path: String, textures: [String] = [], addons: [UInt32] = [],
        alternates: [ModelData.AlternateTexture] = []
    ) -> ModelData {
        ModelData(
            path: path, textureHashFields: [hashes(textures, addons: addons)],
            formVersion: 44, alternateTextures: alternates
        )
    }

    @Test func listsTexturesAddonsAndTextureSetsBeforeTheModel() throws {
        let textureSet = try TextureSet(record: Fixture.record("TXST", formID: 0x50, fields: [
            ("TX00", Fixture.zstring("plants\\moss.dds")),
            ("TX01", Fixture.zstring("Textures\\Plants\\Moss_n.dds"))
        ]))
        let alternate = ModelData.AlternateTexture(
            shapeName: "Wall", textureSet: FormID(0x50), shapeIndex: 0
        )
        let plan = CellWarmupPlan(
            models: [Self.model(
                "Walls\\Stone.nif", textures: [Self.wall, Self.wallNormal], addons: [7, 8],
                alternates: [alternate]
            )],
            textureSets: [0x50: textureSet],
            addOns: [7: Self.model("effects\\smoke.nif", textures: [Self.moss], addons: [7])],
            archivePath: Self.path
        )
        #expect(plan.meshes == ["meshes\\effects\\smoke.nif", "meshes\\walls\\stone.nif"])
        #expect(plan.textures == [
            Self.wall, Self.wallNormal, Self.moss, "textures\\plants\\moss_n.dds"
        ])
    }

    @Test func dropsTriplesNoArchiveHoldsAndRepeats() {
        let plan = CellWarmupPlan(
            models: [
                Self.model("a.nif", textures: [Self.wall, "textures\\loose\\only.dds"]),
                Self.model("a.nif", textures: [Self.wall])
            ],
            textureSets: [:], addOns: [:], archivePath: Self.path
        )
        #expect(plan.meshes == ["meshes\\a.nif"])
        #expect(plan.textures == [Self.wall])
    }
}
