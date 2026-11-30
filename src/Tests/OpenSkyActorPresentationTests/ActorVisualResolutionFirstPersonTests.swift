// The first-person projection of a resolved actor visual, and the ARMA
// MOD4/MOD5 decode behind it. Synthetic fixtures throughout.

@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct ArmorAddonFirstPersonModelTests {
    private func addon(
        maleFirstPerson: String?,
        femaleFirstPerson: String?
    ) throws -> ArmorAddon {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("FirstPersonAA"))
        fields += ESMFixture.field("MOD2", ESMFixture.zstring("armor\\m.nif"))
        fields += ESMFixture.field("MOD3", ESMFixture.zstring("armor\\f.nif"))
        if let maleFirstPerson {
            fields += ESMFixture.field("MOD4", ESMFixture.zstring(maleFirstPerson))
        }
        if let femaleFirstPerson {
            fields += ESMFixture.field("MOD5", ESMFixture.zstring(femaleFirstPerson))
        }
        return try ArmorAddon(
            record: InventoryFixture.record(
                ESMFixture.record("ARMA", formID: 0x7000, data: fields)
            )
        )
    }

    @Test func decodesBothFirstPersonModels() throws {
        let armature = try addon(
            maleFirstPerson: "armor\\1stm.nif", femaleFirstPerson: "armor\\1stf.nif"
        )
        #expect(armature.maleFirstPersonModelPath == "armor\\1stm.nif")
        #expect(armature.femaleFirstPersonModelPath == "armor\\1stf.nif")
        #expect(armature.firstPersonModelPath(female: false) == "armor\\1stm.nif")
        #expect(armature.firstPersonModelPath(female: true) == "armor\\1stf.nif")
        // The third-person models are untouched by the new fields.
        #expect(armature.maleModelPath == "armor\\m.nif")
        #expect(armature.femaleModelPath == "armor\\f.nif")
    }

    /// The game's order: male `MOD4`, else `MOD2`; female `MOD5`, else `MOD4`, else `MOD3`,
    /// else `MOD2`.
    @Test func fallsBackInTheGamesOrder() throws {
        let maleOnly = try addon(maleFirstPerson: "armor\\1stm.nif", femaleFirstPerson: nil)
        #expect(maleOnly.firstPersonModelPath(female: true) == "armor\\1stm.nif")
        let femaleOnly = try addon(maleFirstPerson: nil, femaleFirstPerson: "armor\\1stf.nif")
        #expect(femaleOnly.firstPersonModelPath(female: false) == "armor\\m.nif")
    }

    /// An armature with neither first-person model takes its third-person one, so iron
    /// gauntlets still show on the arms.
    @Test func absentFirstPersonModelsFallBackToTheThirdPersonModel() throws {
        let bare = try addon(maleFirstPerson: nil, femaleFirstPerson: nil)
        #expect(bare.maleFirstPersonModelPath == nil)
        #expect(bare.femaleFirstPersonModelPath == nil)
        #expect(bare.firstPersonModelPath(female: false) == "armor\\m.nif")
        #expect(bare.firstPersonModelPath(female: true) == "armor\\f.nif")
    }
}

struct ActorVisualResolutionFirstPersonTests {
    private static let rigPath = "meshes\\actors\\character\\_1stperson\\skeleton.nif"

    private func part(
        armature: UInt32,
        model: String,
        firstPerson: String?,
        slots: BodySlots = [.body]
    ) -> ResolvedBodyPart {
        ResolvedBodyPart(
            origin: .outfit(FormID(0x100)),
            armature: FormID(armature),
            modelPath: model,
            firstPersonModelPath: firstPerson,
            slots: slots
        )
    }

    private func visual(parts: [ResolvedBodyPart]) -> ResolvedActorVisual {
        ResolvedActorVisual(
            appearance: appearance(),
            skeletonPath: "actors\\character\\character assets\\skeleton.nif",
            skin: FormID(0x200),
            equippedSlots: [.body],
            parts: parts,
            attachments: [ResolvedAttachment(
                modelPath: "weapons\\sword.nif", bone: "Weapon"
            )],
            usesRuntimeEquipment: true,
            faceGenMeshPath: "meshes\\face.nif",
            faceGenTintPath: "textures\\face.dds",
            skips: []
        )
    }

    @Test func swapsEveryPartOntoItsFirstPersonModel() {
        let projected = visual(parts: [
            part(armature: 1, model: "armor\\torso.nif", firstPerson: "armor\\1sttorso.nif"),
            part(armature: 2, model: "armor\\hands.nif", firstPerson: "armor\\1sthands.nif")
        ]).firstPersonProjection(skeletonPath: Self.rigPath)

        #expect(projected.parts.map(\.modelPath) == [
            "armor\\1sttorso.nif", "armor\\1sthands.nif"
        ])
        #expect(projected.skeletonPath == Self.rigPath)
        #expect(projected.parts.map(\.armature) == [FormID(1), FormID(2)])
        #expect(projected.skips.isEmpty)
    }

    /// The flagged assumption, pinned: a piece with no MOD4/MOD5 is dropped and
    /// says so, rather than falling back to its third-person mesh.
    @Test func dropsPiecesWithNoFirstPersonModel() {
        let projected = visual(parts: [
            part(armature: 1, model: "armor\\torso.nif", firstPerson: "armor\\1sttorso.nif"),
            part(armature: 2, model: "armor\\helmet.nif", firstPerson: nil)
        ]).firstPersonProjection(skeletonPath: Self.rigPath)

        #expect(projected.parts.map(\.modelPath) == ["armor\\1sttorso.nif"])
        #expect(projected.skips == [
            AppearanceSkip(subject: FormID(2), reason: .noFirstPersonModel)
        ])
    }

    /// Only parts in the race's `BOD2` slots are placed: a helmet in slot 30 is not.
    @Test func placesOnlyPartsInTheRacesSlots() {
        let projected = visual(parts: [
            part(armature: 1, model: "armor\\torso.nif", firstPerson: "armor\\1sttorso.nif"),
            part(
                armature: 2, model: "armor\\helmet.nif", firstPerson: nil,
                slots: BodySlots(rawValue: 1 << 1)
            )
        ]).firstPersonProjection(skeletonPath: Self.rigPath, raceSlots: [.body])

        #expect(projected.parts.map(\.modelPath) == ["armor\\1sttorso.nif"])
        #expect(projected.skips == [
            AppearanceSkip(subject: FormID(2), reason: .notInFirstPersonSlots)
        ])
    }

    /// The M12 attachment carries across untouched — the bone is spelled the
    /// same in both rigs — and the FaceGen head does not, because the eye is
    /// inside it.
    @Test func keepsAttachmentsAndDropsTheHead() {
        let projected = visual(parts: [
            part(armature: 1, model: "armor\\torso.nif", firstPerson: "armor\\1sttorso.nif")
        ]).firstPersonProjection(skeletonPath: Self.rigPath)

        #expect(projected.attachments.map(\.bone) == ["Weapon"])
        #expect(projected.attachments.map(\.modelPath) == ["weapons\\sword.nif"])
        #expect(projected.faceGenMeshPath == nil)
        #expect(projected.faceGenTintPath == nil)
    }

    /// The projection is of one resolve, so the equipped set and the slot mask
    /// it produced are the same values in both rigs. That is what makes an
    /// equip change reach the arms without a second resolution chain.
    @Test func carriesTheEquippedStateThrough() {
        let source = visual(parts: [
            part(armature: 1, model: "armor\\torso.nif", firstPerson: "armor\\1sttorso.nif")
        ])
        let projected = source.firstPersonProjection(skeletonPath: Self.rigPath)
        #expect(projected.equippedSlots == source.equippedSlots)
        #expect(projected.usesRuntimeEquipment == source.usesRuntimeEquipment)
        #expect(projected.skin == source.skin)
        #expect(projected.appearance == source.appearance)
    }

    /// Skips the third-person resolve already recorded are kept rather than
    /// replaced, so a dangling armature stays reported in both rigs.
    @Test func preservesUpstreamSkips() {
        var source = visual(parts: [])
        source = ResolvedActorVisual(
            appearance: source.appearance,
            skeletonPath: source.skeletonPath,
            skin: source.skin,
            equippedSlots: source.equippedSlots,
            parts: [part(armature: 9, model: "a.nif", firstPerson: nil)],
            attachments: source.attachments,
            usesRuntimeEquipment: source.usesRuntimeEquipment,
            faceGenMeshPath: source.faceGenMeshPath,
            faceGenTintPath: source.faceGenTintPath,
            skips: [AppearanceSkip(subject: FormID(5), reason: .danglingArmature)]
        )
        let projected = source.firstPersonProjection(skeletonPath: Self.rigPath)
        #expect(projected.skips == [
            AppearanceSkip(subject: FormID(5), reason: .danglingArmature),
            AppearanceSkip(subject: FormID(9), reason: .noFirstPersonModel)
        ])
    }
}
