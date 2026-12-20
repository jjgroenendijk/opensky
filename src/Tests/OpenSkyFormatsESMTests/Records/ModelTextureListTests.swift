// MODT over synthetic fields, by form version
// (docs/skyrim/formats/records.md#model-texture-hashes).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ModelTextureListTests {
    private typealias Fixture = ESMFixture

    private static let colour = ArchiveResourceID(path: "textures\\a\\wall.dds")
    private static let normal = ArchiveResourceID(path: "textures\\a\\wall_n.dds")

    private static func triple(_ id: ArchiveResourceID) -> Data {
        Fixture.u32(id.file, id.fileExtension, id.folder)
    }

    @Test func readsPlainTriplesBeforeVersion40() throws {
        let data = Self.triple(Self.colour) + Self.triple(Self.normal)
        let list = try ModelTextureList(data: data, formVersion: 39)
        #expect(list.textures == [Self.colour, Self.normal])
        #expect(list.addonIndexes.isEmpty)
    }

    @Test func ignoresTheListBeforeVersion38() throws {
        let list = try ModelTextureList(data: Self.triple(Self.colour), formVersion: 37)
        #expect(list.textures.isEmpty)
    }

    @Test func readsTexturesThenAddonsAfterTheHeader() throws {
        let data = Fixture.u32(2, 1, 2) + Self.triple(Self.colour) + Fixture.u32(7, 9)
        let list = try ModelTextureList(data: data, formVersion: 44)
        #expect(list.textures == [Self.colour])
        #expect(list.addonIndexes == [7, 9])
    }

    @Test func aHeaderOfOneHasNoAddonCount() throws {
        let data = Fixture.u32(1, 1) + Self.triple(Self.normal)
        let list = try ModelTextureList(data: data, formVersion: 44)
        #expect(list.textures == [Self.normal])
        #expect(list.addonIndexes.isEmpty)
    }

    @Test func skipsHeaderWordsPastTheCounts() throws {
        let data = Fixture.u32(3, 1, 0, 0xDEAD) + Self.triple(Self.colour)
        let list = try ModelTextureList(data: data, formVersion: 44)
        #expect(list.textures == [Self.colour])
    }

    @Test func aShortListThrows() {
        #expect(throws: (any Error).self) {
            try ModelTextureList(
                data: Fixture.u32(2, 2, 0) + Self.triple(Self.colour),
                formVersion: 44
            )
        }
    }

    @Test func aSecondFieldAppendsAndKeepsTheFormVersion() throws {
        let record = try Fixture.record("STAT", version: 39, fields: [
            ("MODL", Fixture.zstring("wall.nif")),
            ("MODT", Self.triple(Self.colour)),
            ("MODT", Self.triple(Self.normal))
        ])
        let model = try StaticObject(record: record).model
        #expect(model?.formVersion == 39)
        #expect(model?.textureList.textures == [Self.colour, Self.normal])
    }
}
