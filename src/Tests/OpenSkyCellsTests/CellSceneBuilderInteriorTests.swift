// Interior + door scene-build tests. Synthetic plugin/NIF fixtures only.

import Metal
import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

extension CellSceneBuilderTests {
    @Test(.enabled(if: Self.hasDevice)) func buildsInteriorDespiteWrongGroupLabels() throws {
        try writeLooseFile("meshes/arch/door.nif", collisionRenderNIF())
        let interiorID: UInt32 = 0x0001_38CA // decimal 80,074 -> block 4 / sub-block 7
        let insideDoor = refrRecord(
            formID: 0x300,
            base: 0x100,
            position: SIMD3(40, 50, 60),
            teleport: TeleportFixture(
                door: 0x200, position: SIMD3(1, 2, 3), rotation: .zero
            )
        )
        let bytes = plugin(
            modelBaseRecords: [
                "DOOR": modelBaseRecord(
                    type: "DOOR", formID: 0x100, modelPath: "arch\\door.nif"
                )
            ],
            interiorRecords: interiorCellGroup(
                formID: interiorID, refs: insideDoor, blockLabel: 9, subBlockLabel: 8
            )
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(pluginData: bytes, device: device)
        let scene = try builder.interiorBuilder.buildInteriorScene(cellFormID: FormID(interiorID))

        #expect(scene.location == .interior(FormID(interiorID)))
        #expect(scene.summary.drawnRefCount == 1)
        #expect(scene.renderScene.terrain.isEmpty)
        #expect(scene.renderScene.sky == nil)
        #expect(scene.doors.map(\.reference) == [FormID(0x300)])
        #expect(scene.staticCollision.location == .interior(FormID(interiorID)))
        #expect(scene.staticCollision.stats.shapeCount == 1)

        // A cell is entered as the console's coc does: with no marker, at its reference.
        let entry = try builder.doorTransitions.buildDoorTransition(
            from: FormID(interiorID), worldspaceEditorID: "Tamriel"
        )
        #expect(entry.scene.location == .interior(FormID(interiorID)))
        #expect(entry.destinationDoor == FormID(interiorID))
        #expect(entry.destinationPlacement.position == SIMD3(40, 50, 60))
    }

    /// The references to the `LMHP` default object hide door markers.
    @Test(.enabled(if: Self.hasDevice)) func anInteriorListsItsHidePlanes() throws {
        let interiorID: UInt32 = 0x589
        var defaults = Data("LMHP".utf8)
        defaults.appendUInt32(0x100)
        let refs = refrRecord(
            formID: 0x300, base: 0x100, position: SIMD3(1000, 0, 50), scale: 2
        ) + refrRecord(formID: 0x301, base: 0x101)
        let bytes = plugin(
            modelBaseRecords: [
                "STAT": modelBaseRecord(type: "STAT", formID: 0x100, modelPath: nil),
                "DOBJ": ESMFixture.recordBytes("DOBJ", formID: 0x31, fields: [("DNAM", defaults)])
            ],
            interiorRecords: interiorCellGroup(
                formID: interiorID, refs: refs, blockLabel: 7, subBlockLabel: 1
            )
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(pluginData: bytes, device: device)
        let scene = try builder.interiorBuilder.buildInteriorScene(cellFormID: FormID(interiorID))
        #expect(scene.localMapHidePlanes == [LocalMapHidePlane(
            placement: PlacedReference.Placement(
                position: SIMD3(1000, 0, 50), rotation: .zero
            ), scale: 2
        )])
    }

    @Test(.enabled(if: Self.hasDevice)) func resolvesDoorPairIntoOwningCells() throws {
        try writeLooseFile("meshes/arch/door.nif", unitNIF())
        let interiorID: UInt32 = 0x0001_38CA
        let outsideDoor = refrRecord(
            formID: 0x200,
            base: 0x100,
            position: SIMD3(26000, -6000, 100),
            teleport: TeleportFixture(
                door: 0x300,
                position: SIMD3(100, 200, 300),
                rotation: SIMD3(0.1, 0, 1.2)
            )
        )
        let insideDoor = refrRecord(
            formID: 0x300,
            base: 0x100,
            position: SIMD3(100, 200, 300),
            teleport: TeleportFixture(
                door: 0x200,
                position: SIMD3(26000, -6000, 100),
                rotation: SIMD3(0, 0, -0.5)
            )
        )
        let bytes = plugin(
            modelBaseRecords: [
                "DOOR": modelBaseRecord(
                    type: "DOOR", formID: 0x100, modelPath: "arch\\door.nif"
                )
            ],
            extraWorldChildren: persistentActorCell(
                refs: outsideDoor,
                cellID: 0x40,
                editorID: "Persistent"
            ),
            interiorRecords: interiorCellGroup(formID: interiorID, refs: insideDoor)
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(pluginData: bytes, device: device)

        let exterior = try builder.buildScene(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )
        #expect(exterior.doors.map(\.reference) == [FormID(0x200)])

        let enter = try builder.doorTransitions.buildDoorTransition(
            from: FormID(0x200), worldspaceEditorID: "Tamriel"
        )
        #expect(enter.destinationDoor == FormID(0x300))
        #expect(enter.destinationPlacement.position == SIMD3(100, 200, 300))
        #expect(enter.scene.location == .interior(FormID(interiorID)))

        let leave = try builder.doorTransitions.buildDoorTransition(
            from: FormID(0x300), worldspaceEditorID: "Tamriel"
        )
        #expect(leave.destinationDoor == FormID(0x200))
        #expect(leave.scene.location == .exterior(CellCoordinate(x: 6, y: -2)))
    }
}
