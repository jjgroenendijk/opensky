// A decapitated look splits into a body and a head piece. Synthetic fixtures throughout.

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct ActorVisualDecapitationTests {
    private func part(_ armature: UInt32, _ model: String, _ slots: BodySlots) -> ResolvedBodyPart {
        ResolvedBodyPart(
            origin: .outfit(FormID(0x100)), armature: FormID(armature), modelPath: model,
            firstPersonModelPath: nil, slots: slots
        )
    }

    private func visual(parts: [ResolvedBodyPart]) -> ResolvedActorVisual {
        ResolvedActorVisual(
            appearance: appearance(),
            skeletonPath: "actors\\character\\character assets\\skeleton.nif",
            skin: FormID(0x200),
            equippedSlots: [.body],
            parts: parts,
            attachments: [ResolvedAttachment(modelPath: "weapons\\sword.nif", bone: "Weapon")],
            usesRuntimeEquipment: true,
            faceGenMeshPath: "meshes\\face.nif",
            faceGenTintPath: "textures\\face.dds",
            skips: []
        )
    }

    private let gore = [
        ResolvedBodyPart(
            origin: .outfit(FormID(0x300)), armature: FormID(0x301), modelPath: "neck.nif",
            firstPersonModelPath: nil, slots: [.decapitate]
        ),
        ResolvedBodyPart(
            origin: .outfit(FormID(0x300)), armature: FormID(0x302), modelPath: "headgore.nif",
            firstPersonModelPath: nil, slots: [.decapitatedHead]
        )
    ]

    @Test func eachPieceKeepsItsOwnSideOfTheLook() {
        let cut = visual(parts: [
            part(1, "cuirass.nif", [.body]),
            part(2, "helmet.nif", [.head, .hair]),
            part(3, "hood.nif", [.hair, .body])
        ]).decapitated(gore: gore)

        #expect(cut.body.parts.map(\.modelPath) == ["cuirass.nif", "hood.nif", "neck.nif"])
        #expect(cut.body.parts.map(\.cut) == [
            DismemberCut(side: .body, keepsUnpartitioned: true),
            DismemberCut(side: .body, keepsUnpartitioned: true),
            nil
        ])
        #expect(cut.body.attachments.count == 1, "the weapon stays in the hand")
        #expect(cut.body.headCut == DismemberCut(side: .body, keepsUnpartitioned: false))

        #expect(cut.head?.parts.map(\.modelPath) == ["helmet.nif", "hood.nif", "headgore.nif"])
        #expect(cut.head?.parts.map(\.cut) == [
            nil, DismemberCut(side: .head, keepsUnpartitioned: false), nil
        ])
        #expect(cut.head?.attachments.isEmpty == true)
        #expect(cut.head?.faceGenMeshPath == "meshes\\face.nif")
        #expect(cut.head?.headCut == DismemberCut(side: .head, keepsUnpartitioned: true))
    }

    /// Armour over the race's head slot leaves no head to build; over its hair slot, the
    /// head loses its hair.
    @Test func theRaceHeadAndHairSlotsDecideTheHead() {
        let look = visual(parts: [part(1, "body.nif", [.body])])
        #expect(look.decapitated(gore: [], headSlots: [.body]).head == nil)
        var hairy = look
        hairy.headParts = HeadPartSet(parts: [
            Self.headPart(0x10, .hair), Self.headPart(0x11, .eyes)
        ], misses: [])
        let bald = hairy.decapitated(gore: [], headSlots: [.head], hairSlots: [.body])
        #expect(bald.head?.headParts.parts.map(\.formID) == [FormID(0x11)])
        let kept = hairy.decapitated(gore: [], headSlots: [.head], hairSlots: [.hair])
        #expect(kept.head?.headParts.parts.count == 2)
    }

    private static func headPart(_ id: UInt32, _ type: HeadPart.PartType) -> ResolvedHeadPart {
        ResolvedHeadPart(
            formID: FormID(id), editorID: nil, partType: type, origin: .raceDefault,
            modelPath: "p.nif",
            diffuseTexture: nil, normalTexture: nil, tint: nil
        )
    }

    @Test func aRaceWithoutGoreStillSplits() {
        let cut = visual(parts: [part(1, "body.nif", [.body])]).decapitated(gore: [])
        #expect(cut.body.parts.map(\.modelPath) == ["body.nif"])
        #expect(cut.head?.parts.isEmpty == true)
        #expect(cut.head?.faceGenMeshPath != nil)
    }
}

/// The race's `DNAM` armour for the actor's own sex cuts only when one of its armatures
/// fits the race's armour race and has a model for that sex.
struct DecapitationArmourRuleTests {
    private static let nord: UInt32 = 0x100
    private static let elf: UInt32 = 0x101

    private func race(_ formID: UInt32, male: UInt32, female: UInt32, armorRace: UInt32? = nil)
        throws -> Race
    {
        var data = Data(count: 0x20)
        data.appendUInt32(0x3)
        var fields = ESMFixture.field("DATA", data) + ESMFixture.field("NAM3", Data())
        var pair = Data()
        pair.appendUInt32(male)
        pair.appendUInt32(female)
        fields += ESMFixture.field("DNAM", pair)
        if let armorRace {
            var link = Data()
            link.appendUInt32(armorRace)
            fields += ESMFixture.field("RNAM", link)
        }
        return try Race(
            record: ESMFixture.parseRecord(ESMFixture.record("RACE", formID: formID, data: fields)),
            localized: false
        )
    }

    private func link(_ type: String, _ formID: UInt32) -> Data {
        var data = Data()
        data.appendUInt32(formID)
        return ESMFixture.field(type, data)
    }

    private func slots(_ slots: BodySlots) -> Data {
        var data = Data()
        data.appendUInt32(slots.rawValue)
        data.appendUInt32(0)
        return ESMFixture.field("BOD2", data)
    }

    private func resolver(races: [Race]) throws -> ActorVisualResolver {
        let base = makeResolver()
        let armour = try Armor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ARMO", formID: 0x700, data: link("MODL", 0x710)
        )), localized: false)
        let neck = try ArmorAddon(record: ESMFixture.parseRecord(ESMFixture.record(
            "ARMA", formID: 0x710,
            data: slots(.decapitate) + link("RNAM", Self.nord)
                + ESMFixture.field("MOD2", ESMFixture.zstring("neck.nif"))
        )))
        return ActorVisualResolver(
            races: Dictionary(uniqueKeysWithValues: races.map { ($0.formID.rawValue, $0) }),
            armors: [0x700: armour],
            armorAddons: [0x710: neck],
            outfits: base.outfits,
            leveledItems: base.leveledItems,
            formIDResolver: base.formIDResolver
        )
    }

    @Test func eachSexTakesOnlyItsOwnArmour() throws {
        let resolver = try resolver(races: [race(Self.nord, male: 0x700, female: 0)])
        #expect(resolver.decapitationArmour(race: FormID(Self.nord), female: false) != nil)
        #expect(resolver.decapitationArmour(race: FormID(Self.nord), female: true) == nil)
    }

    @Test func aFemaleUsesTheMaleModelOfAFittingArmature() throws {
        let resolver = try resolver(races: [race(Self.nord, male: 0x700, female: 0x700)])
        #expect(resolver.decapitationArmour(race: FormID(Self.nord), female: true) != nil)
    }

    @Test func anArmatureMustFitTheArmourRace() throws {
        let resolver = try resolver(races: [
            race(Self.elf, male: 0x700, female: 0x700),
            race(0x102, male: 0x700, female: 0x700, armorRace: Self.nord)
        ])
        #expect(resolver.decapitationArmour(race: FormID(Self.elf), female: false) == nil)
        #expect(resolver.decapitationArmour(race: FormID(0x102), female: false) != nil)
    }

    /// With an `RNAM`, armour addons are matched against the armour race only.
    @Test func anArmourRaceWearsAddonsMadeForThatRace() throws {
        let resolver = try resolver(races: [
            race(Self.elf, male: 0x700, female: 0x700),
            race(0x102, male: 0x700, female: 0x700, armorRace: Self.nord)
        ])
        #expect(resolver.armourRace(of: FormID(0x102)) == FormID(Self.nord))
        #expect(resolver.armourRace(of: FormID(Self.elf)) == FormID(Self.elf))
        let armour = try #require(resolver.armors[0x700])
        func models(race: UInt32) -> [String] {
            var seen: Set<UInt32> = []
            var skips: [AppearanceSkip] = []
            let selection = ActorVisualResolver.PartSelection(
                origin: .outfit(FormID(0x900)), race: FormID(race), female: false, mask: nil
            )
            return resolver.bodyParts(of: armour, selection: selection, seen: &seen, skips: &skips)
                .map(\.part.modelPath)
        }
        #expect(models(race: 0x102) == ["neck.nif"])
        #expect(models(race: Self.elf).isEmpty)
    }

    @Test func theGoreFollowsTheSameRule() throws {
        let resolver = try resolver(races: [race(Self.nord, male: 0x700, female: 0)])
        func look(female: Bool) -> ResolvedActorVisual {
            ResolvedActorVisual(
                appearance: appearance(female: female, race: Self.nord), skeletonPath: nil,
                skin: FormID(0x200), equippedSlots: [], parts: [], attachments: [],
                usesRuntimeEquipment: false, faceGenMeshPath: nil, faceGenTintPath: nil, skips: []
            )
        }
        #expect(resolver.decapitationGore(for: look(female: false))
            .map(\.modelPath) == ["neck.nif"])
        #expect(resolver.decapitationGore(for: look(female: true)).isEmpty)
        let cut = resolver.decapitate(look(female: false))
        #expect(cut.body.parts.map(\.modelPath) == ["neck.nif"])
        #expect(cut.head != nil, "a race with no head slot keeps the head")
    }

    /// With gore off the head stays on, and the armour takes the place of a piece it meets.
    @Test func anUncutActorWearsTheArmourInPlaceOfThePieceItMeets() throws {
        let resolver = try resolver(races: [race(Self.nord, male: 0x700, female: 0)])
        func part(_ origin: ResolvedBodyPart.Origin, _ slots: BodySlots) -> ResolvedBodyPart {
            ResolvedBodyPart(
                origin: origin, armature: FormID(0x301), modelPath: "part.nif",
                firstPersonModelPath: nil, slots: slots
            )
        }
        let skin = part(.skin(FormID(0x200)), [.body, .decapitate])
        let cuirass = part(.outfit(FormID(0x300)), [.body])
        let collar = part(.outfit(FormID(0x302)), [.decapitate])
        var look = ResolvedActorVisual(
            appearance: appearance(female: false, race: Self.nord), skeletonPath: nil,
            skin: FormID(0x200), equippedSlots: [], parts: [skin, cuirass, collar],
            attachments: [], usesRuntimeEquipment: false, faceGenMeshPath: nil,
            faceGenTintPath: nil, skips: []
        )
        look.heightScale = 1.1
        let dressed = resolver.wearingDecapitationArmour(look)
        #expect(dressed.parts.dropLast() == [skin, cuirass])
        #expect(dressed.parts.last?.modelPath == "neck.nif")
        #expect(dressed.headCut == nil)
        #expect(dressed.heightScale == 1.1)
    }
}
