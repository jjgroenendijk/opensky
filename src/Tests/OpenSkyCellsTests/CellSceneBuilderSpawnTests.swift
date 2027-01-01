// Spawned references and loose items in `CellSceneBuilder`: an item resolves a
// model, a collision shape, and a `.take` interaction, as does a dropped one.

import Foundation
import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

extension CellSceneBuilderTests {
    /// A plugin with one MISC base and, optionally, one authored REFR placing
    /// it. Item bases carry the same EDID/FULL/MODL shape MSTT does, which is
    /// why `modelBaseRecord` builds them unchanged.
    func itemPlugin(
        placedItem: Data = Data(),
        displayName: String? = "Iron Sword",
        type: String = "MISC"
    ) -> Data {
        plugin(
            temporaryRefs: placedItem,
            modelBaseRecords: [
                type: modelBaseRecord(
                    type: type,
                    formID: 0x100,
                    modelPath: "arch\\solid.nif",
                    displayName: displayName
                )
            ]
        )
    }

    // MARK: - Loose items are first-class

    /// Before this issue a MISC base was not in `ModelBase.supportedTypes`, so
    /// its placed reference counted as an unsupported base and drew nothing.
    @Test(.enabled(if: Self.hasDevice))
    func placedItemReferenceDrawsAndOffersTake() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let scene = try build(pluginData: itemPlugin(
            placedItem: refrRecord(formID: 0x200, base: 0x100, position: SIMD3(10, 20, 30))
        ))

        #expect(scene.summary.drawnRefCount == 1)
        #expect(scene.summary.unsupportedBaseSkipCount == 0)
        #expect(instanceTranslations(scene) == [SIMD3(10, 20, 30)])
        let interaction = try #require(scene.interactions[FormID(0x200)])
        #expect(interaction.action == .take)
        // The HUD composes its prompt as label plus name, so this reads
        // "Take Iron Sword" without the section knowing what an item is.
        #expect(interaction.actionLabel == "Take")
        #expect(interaction.name == "Iron Sword")
        #expect(scene.staticCollision.shapes.contains { $0.reference == FormID(0x200) })
    }

    @Test(.enabled(if: Self.hasDevice), arguments: ["KEYM", "SLGM", "APPA"])
    func minorItemFamiliesOfferTake(type: String) throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let scene = try build(pluginData: itemPlugin(
            placedItem: refrRecord(formID: 0x200, base: 0x100, position: .zero),
            type: type
        ))
        #expect(scene.summary.drawnRefCount == 1)
        #expect(scene.interactions[FormID(0x200)]?.action == .take)
    }

    // MARK: - Spawned references

    /// A city world and Tamriel share grid coordinates.
    @Test(.enabled(if: Self.hasDevice), arguments: [("tamriel", 1), ("WhiterunWorld", 0)])
    func aSpawnIsDrawnOnlyInItsOwnWorldspace(worldspace: String, drawn: Int) throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let scene = try build(
            pluginData: itemPlugin(),
            state: spawnState(base: 0x100, position: SIMD3(400, 500, 600), worldspace: worldspace)
        )
        #expect(scene.summary.spawnedRefCount == drawn)
    }

    @Test(.enabled(if: Self.hasDevice))
    func spawnedReferenceRendersAndCollidesAtItsPlacement() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let pluginData = itemPlugin()
        #expect(try build(pluginData: pluginData).summary.drawnRefCount == 0)

        let scene = try build(
            pluginData: pluginData,
            state: spawnState(base: 0x100, position: SIMD3(400, 500, 600))
        )
        #expect(scene.summary.spawnedRefCount == 1)
        #expect(scene.summary.drawnRefCount == 1)
        #expect(scene.summary.referenceAccountingIsExact)
        #expect(instanceTranslations(scene) == [SIMD3(400, 500, 600)])

        // Mesh and collision come off the same effective reference array, so a
        // spawned object is solid exactly where it is drawn.
        let spawned = FormID(0xFF00_0001)
        let shape = try #require(
            scene.staticCollision.shapes.first { $0.reference == spawned }
        )
        let radius = NIFCollisionModel.havokToEngineScale
        #expect(abs(shape.bounds.min.x - (400 - radius)) < 0.01)
        #expect(abs(shape.bounds.max.z - (600 + radius)) < 0.01)

        // And it is takeable again, with its stack count carried on the
        // synthesized REFR exactly as an authored XCNT would be.
        let interaction = try #require(scene.interactions[spawned])
        #expect(interaction.action == .take)
        let entry = try #require(scene.references[.generated(1)])
        #expect(entry.placedReference?.itemCount == 1)
        #expect(entry.isPersistent)
    }

    @Test(.enabled(if: Self.hasDevice))
    func spawnedReferenceCarriesItsStackCountAndScale() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let scene = try build(
            pluginData: itemPlugin(),
            state: spawnState(base: 0x100, position: .zero, scale: 3, count: 7)
        )
        let entry = try #require(scene.references[.generated(1)])
        #expect(entry.placedReference?.itemCount == 7)
        #expect(entry.placedReference?.scale == 3)
    }

    /// A spawn naming a different cell belongs to that cell, not to this one:
    /// dropping something in Whiterun must not make it appear in Riverwood.
    @Test(.enabled(if: Self.hasDevice))
    func spawnInAnotherCellIsNotPlacedHere() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let scene = try build(
            pluginData: itemPlugin(),
            state: spawnState(
                base: 0x100,
                position: SIMD3(1, 2, 3),
                location: .exterior(CellCoordinate(x: 0, y: 0))
            )
        )
        #expect(scene.summary.spawnedRefCount == 0)
        #expect(scene.summary.drawnRefCount == 0)
        #expect(scene.references.isEmpty)
    }

    /// A move decides which cell draws a spawned object, not the cell it was made in.
    @Test(.enabled(if: Self.hasDevice), arguments: [true, false])
    func aMovedSpawnIsDrawnWhereItWent(comesHere: Bool) throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let elsewhere = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
        let moved = ReferenceRelocation(location: comesHere ? Self.spawnCell : elsewhere)
        let scene = try build(
            pluginData: itemPlugin(),
            state: spawnState(
                base: 0x100, position: SIMD3(1, 2, 3),
                location: comesHere ? elsewhere : Self.spawnCell,
                deltas: [.relocation: moved.erased]
            )
        )
        #expect(scene.summary.spawnedRefCount == (comesHere ? 1 : 0))
    }

    /// Runtime state resolves over a spawned object exactly as it does over an
    /// authored one, because both go through `applyRuntimeState` together.
    @Test(.enabled(if: Self.hasDevice))
    func runtimeStateAppliesToSpawnedReferencesToo() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let hidden = try build(
            pluginData: itemPlugin(),
            state: spawnState(
                base: 0x100,
                position: SIMD3(1, 2, 3),
                deltas: [.enableState: ReferenceEnableState.disabled.erased]
            )
        )
        #expect(hidden.summary.spawnedRefCount == 1)
        #expect(hidden.summary.drawnRefCount == 0)
        #expect(hidden.summary.runtimeDisabledSkipCount == 1)
        #expect(hidden.summary.referenceAccountingIsExact)

        let moved = try build(
            pluginData: itemPlugin(),
            state: spawnState(
                base: 0x100,
                position: SIMD3(1, 2, 3),
                deltas: [.transform: ReferenceTransformOverride(
                    position: SIMD3(70, 80, 90)
                ).erased]
            )
        )
        #expect(instanceTranslations(moved) == [SIMD3(70, 80, 90)])
    }

    @Test(.enabled(if: Self.hasDevice))
    func aSpawnedObjectCarriesTheScriptsOfItsBase() throws {
        let vmad = ESMFixture.field(
            "VMAD", VMADFixture.payload(scripts: [.init("LightScript", properties: [])])
        )
        let scene = try build(
            pluginData: plugin(modelBaseRecords: ["LIGH": ESMFixture.record(
                "LIGH", formID: 0x100, data: vmad + ESMFixture.field("DATA", Data(count: 48))
            )]),
            state: spawnState(base: 0x100, position: .zero)
        )
        let entry = try #require(scene.references[.generated(1)])
        #expect(entry.scripts.map(\.name) == ["LightScript"])
    }

    /// A spawn whose base is an `NPC_`, such as a quest's created actor, builds as an
    /// actor under its generated key, not as an item.
    @Test(.enabled(if: Self.hasDevice))
    func spawnedActorBuildsAsAnActor() throws {
        try writeLooseFile("meshes/torso_m.nif", unitNIF())
        let scene = try build(
            pluginData: plugin(modelBaseRecords: actorChainRecords(npc: 0x800)),
            state: spawnState(base: 0x800, position: SIMD3(10, 20, 30))
        )
        #expect(scene.summary.actorDrawnCount == 1)
        #expect(scene.summary.drawnRefCount == 0)
        let entry = try #require(scene.references[.generated(1)])
        #expect(entry.placedActor?.base == FormID(0x800))
    }
}
