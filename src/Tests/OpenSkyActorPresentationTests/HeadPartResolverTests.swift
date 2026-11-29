// The assembled head's part set over synthetic HDPT, FLST, TXST, and CLFM
// records: overrides by type, extra parts, the race filter, and colors.

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import Testing

struct HeadPartResolverTests {
    private static let nord = FormID(0x13746)
    private static let elf = FormID(0x13749)

    private static func part(
        _ formID: UInt32,
        type: UInt32,
        model: String? = "part.nif",
        extras: [UInt32] = [],
        flags: UInt8 = 0,
        fields: [(String, Data)] = []
    ) throws -> HeadPart {
        var all = [
            ("EDID", ESMFixture.zstring("Part\(formID)")), ("DATA", ESMFixture.u8(flags)),
            ("PNAM", ESMFixture.u32(type))
        ]
        if let model {
            all.append(("MODL", ESMFixture.zstring(model)))
        }
        all += extras.map { ("HNAM", ESMFixture.u32($0)) } + fields
        return try HeadPart(record: ESMFixture.record("HDPT", formID: formID, fields: all))
    }

    private static func resolver(_ parts: [HeadPart]) throws -> HeadPartResolver {
        try HeadPartResolver(
            headParts: Dictionary(uniqueKeysWithValues: parts.map { ($0.formID.rawValue, $0) }),
            formLists: [0x50: FormList(record: FormListFixture.record(
                formID: 0x50, entries: [nord.rawValue]
            ))],
            textureSets: [0x60: TextureSet(record: ESMFixture.record("TXST", formID: 0x60, fields: [
                ("TX00", ESMFixture.zstring("hair_d.dds")), (
                    "TX01",
                    ESMFixture.zstring("hair_n.dds")
                )
            ]))],
            colors: [
                0x70: ColorForm(record: ESMFixture.record("CLFM", formID: 0x70, fields: [
                    ("CNAM", ESMFixture.u8(255, 0, 0, 0))
                ]), localized: false),
                0x71: ColorForm(record: ESMFixture.record("CLFM", formID: 0x71, fields: [
                    ("CNAM", ESMFixture.u8(0, 0, 255, 0))
                ]), localized: false)
            ]
        )
    }

    @Test func anNPCPartReplacesTheRaceDefaultOfItsType() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 1), Self.part(0x11, type: 3), Self.part(0x20, type: 3),
            Self.part(0x21, type: 0), Self.part(0x22, type: 0)
        ])
        let set = resolver.resolve(
            raceDefaults: [FormID(0x10), FormID(0x11)],
            npcParts: [FormID(0x20), FormID(0x21), FormID(0x22)],
            look: .init(race: Self.nord, isFemale: false, hairColors: [])
        )
        #expect(set.parts.map(\.formID.rawValue) == [0x10, 0x20, 0x21, 0x22])
        #expect(set.parts.map(\.origin) == [.raceDefault, .npcOverride, .npcOverride, .npcOverride])
        #expect(set.misses.isEmpty)
    }

    @Test func extraPartsComeAlongOnceEvenInALoop() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 3, extras: [0x11], flags: 0x08),
            Self.part(0x11, type: 0, extras: [0x12], flags: 0x08),
            Self.part(0x12, type: 0, extras: [0x10], flags: 0x08)
        ])
        let set = resolver.resolve(
            raceDefaults: [], npcParts: [FormID(0x10)], look: .init(
                race: Self.nord,
                isFemale: false,
                hairColors: []
            )
        )
        #expect(set.parts.map(\.formID.rawValue) == [0x10, 0x11, 0x12])
        #expect(set.parts.map(\.origin) == [.npcOverride, .extraPart, .extraPart])
        #expect(set.misses == [HeadPartMiss(reason: .cycle)])
    }

    @Test func theRaceListFiltersAndAMissingPartDegrades() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 1),
            Self.part(0x20, type: 1, fields: [("RNAM", ESMFixture.u32(0x50))]),
            Self.part(0x30, type: 2, model: nil)
        ])
        let elfSet = resolver.resolve(
            raceDefaults: [FormID(0x10)], npcParts: [FormID(0x20), FormID(0x99), FormID(0x30)],
            look: .init(race: Self.elf, isFemale: false, hairColors: [])
        )
        #expect(elfSet.parts.map(\.formID.rawValue) == [0x10])
        #expect(elfSet.misses.map(\.reason) == [.wrongRace, .missingRecord, .noModel])
        let nordSet = resolver.resolve(
            raceDefaults: [FormID(0x10)], npcParts: [FormID(0x20)], look: .init(
                race: Self.nord,
                isFemale: false,
                hairColors: []
            )
        )
        #expect(nordSet.parts.map(\.formID.rawValue) == [0x20])
    }

    @Test func aPartWithoutAMeshCanGroupItsExtraParts() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 3, model: nil, extras: [0x11]),
            Self.part(0x11, type: 0, flags: 0x08)
        ])
        let set = resolver.resolve(
            raceDefaults: [], npcParts: [FormID(0x10)], look: .init(
                race: Self.nord,
                isFemale: false,
                hairColors: []
            )
        )
        #expect(set.parts.map(\.formID.rawValue) == [0x11])
        #expect(set.misses.isEmpty)
    }

    @Test func aPartTakesItsOwnColourThenTheNPCsThenTheRaces() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 3, fields: [
                ("TNAM", ESMFixture.u32(0x60)), ("CNAM", ESMFixture.u32(0x70))
            ]),
            Self.part(0x11, type: 4),
            Self.part(0x12, type: 2, flags: 0x10),
            Self.part(0x13, type: 1, flags: 0x10)
        ])
        let parts = resolver.resolve(
            raceDefaults: [],
            npcParts: [FormID(0x10), FormID(0x11), FormID(0x12), FormID(0x13)],
            look: .init(race: Self.nord, isFemale: false, hairColors: [nil, FormID(0x71)])
        ).parts
        #expect(parts.map(\.tint) == [
            SIMD3(2, 0, 0),
            SIMD3(0, 0, 2),
            SIMD3(0, 0, 2),
            SIMD3(0, 0, 2)
        ])
        #expect(parts[0].diffuseTexture == "hair_d.dds")
        #expect(parts[0].normalTexture == "hair_n.dds")
        #expect(parts[1].diffuseTexture == nil)
        #expect(parts.map(\.usesSolidTint) == [false, false, true, false])
        let eyeSet = try TextureSet(record: ESMFixture.record("TXST", formID: 0x61, fields: []))
        let withEyes = HeadPartSet(parts: parts, misses: []).withEyeTextures(eyeSet)
        #expect(withEyes.parts[2].usesSolidTint)
        let uncoloured = resolver.resolve(
            raceDefaults: [], npcParts: [FormID(0x11)],
            look: .init(race: Self.nord, isFemale: false, hairColors: [nil, nil])
        ).parts
        #expect(uncoloured.map(\.tint) == [.zero], "no colour anywhere is black")
    }

    @Test func anEyeTextureRetexturesOnlyTheEyesInBothHeads() throws {
        let resolver = try Self.resolver([Self.part(0x10, type: 1), Self.part(0x12, type: 2)])
        let set = resolver.resolve(
            raceDefaults: [FormID(0x10), FormID(0x12)], npcParts: [],
            look: .init(race: Self.nord, isFemale: false, hairColors: [])
        )
        let eyes = TextureSet(formID: FormID(0x61), diffusePath: "eyevampire.dds", decal: nil)
        let assembled = set.withEyeTextures(eyes)
        #expect(assembled.parts.map(\.diffuseTexture) == [nil, "eyevampire.dds"])
        #expect(set.eyeSurface(eyes)?.shapes == [ModelSurfaceOverride.ShapeTextures(
            shapeName: "Part18", diffuseTexture: "eyevampire.dds", normalTexture: nil
        )])
        let faceOnly = HeadPartSet(parts: Array(set.parts.prefix(1)), misses: [])
        #expect(faceOnly.eyeSurface(eyes) == nil)
    }

    @Test func aPartForTheOtherSexIsNotWorn() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 3, flags: 0x02), Self.part(0x11, type: 3, flags: 0x04),
            Self.part(0x12, type: 0, flags: 0x06)
        ])
        let ids = [FormID(0x10), FormID(0x11), FormID(0x12)]
        let male = resolver.resolve(
            raceDefaults: [], npcParts: ids, look: .init(
                race: Self.nord,
                isFemale: false,
                hairColors: []
            )
        )
        let female = resolver.resolve(
            raceDefaults: [], npcParts: ids, look: .init(
                race: Self.nord,
                isFemale: true,
                hairColors: []
            )
        )
        #expect(male.parts.map(\.formID.rawValue) == [0x10])
        #expect(female.parts.map(\.formID.rawValue) == [0x11])
        #expect(female.misses.map(\.reason) == [.wrongSex, .wrongSex])
    }

    @Test func aRaceKeepsOneDefaultPerTypeAndNoExtraParts() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 3), Self.part(0x11, type: 3), Self.part(
                0x12,
                type: 0,
                flags: 0x08
            ),
            Self.part(0x13, type: 5), Self.part(0x14, type: 5)
        ])
        let set = resolver.resolve(
            raceDefaults: (0x10 ... 0x14).map { FormID(UInt32($0)) }, npcParts: [],
            look: .init(race: Self.nord, isFemale: false, hairColors: [])
        )
        #expect(set.parts.map(\.formID.rawValue) == [0x10, 0x13, 0x14])
        #expect(set.misses.map(\.reason) == [.notARaceDefault, .notARaceDefault])
    }

    @Test func anExtraPartNeedsItsFlagAndTheParentsSex() throws {
        let resolver = try Self.resolver([
            Self.part(0x10, type: 3, extras: [0x11, 0x12, 0x13], flags: 0x02),
            Self.part(0x11, type: 0), Self.part(0x12, type: 0, flags: 0x0C),
            Self.part(0x13, type: 0, flags: 0x0A)
        ])
        let set = resolver.resolve(
            raceDefaults: [], npcParts: [FormID(0x10)], look: .init(
                race: Self.nord,
                isFemale: false,
                hairColors: []
            )
        )
        #expect(set.parts.map(\.formID.rawValue) == [0x10, 0x13])
        #expect(set.misses.map(\.reason) == [.notAnExtraPart, .wrongSex])
    }
}
