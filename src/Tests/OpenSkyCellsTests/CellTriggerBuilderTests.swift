// Trigger-volume collection: XPRM primitives, SkyrimLayer 12 NIF bodies, the
// excluded primitive types, and unchanged static-collision accounting.

import Foundation
import Metal
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorldTesting
import simd
import Testing

extension CellSceneBuilderTests {
    // MARK: - XPRM primitives

    @Test(.enabled(if: Self.hasDevice)) func placesPrimitiveBoxAsOneTriggerVolume() throws {
        let scene = try build(pluginData: plugin(
            temporaryRefs: primitiveRefrRecord(
                formID: 0x200,
                base: 0x100,
                position: SIMD3(100, 200, 300),
                scale: 2,
                primitive: PrimitiveFixture(halfExtents: SIMD3(10, 20, 30), type: .box)
            ),
            statRecords: statRecord(formID: 0x100, modelPath: nil)
        ))
        let triggers = scene.triggerVolumes
        #expect(triggers.location == .exterior(CellCoordinate(x: 6, y: -2)))
        #expect(triggers.stats.primitiveVolumeCount == 1)
        #expect(triggers.stats.meshVolumeCount == 0)
        let volume = try #require(triggers.volumes.first)
        #expect(volume.reference == .plugin(name: "skyrim.esm", objectID: 0x200))
        #expect(volume.formID == FormID(0x200))
        guard case let .box(halfExtents) = volume.geometry else {
            Issue.record("XPRM box did not become box geometry")
            return
        }
        #expect(halfExtents == SIMD3(10, 20, 30))
        // The game builds a primitive at scale 1, so XSCL 2 changes nothing.
        #expect(volume.bounds.min == SIMD3<Float>(100 - 10, 200 - 20, 300 - 30))
        #expect(volume.bounds.max == SIMD3<Float>(100 + 10, 200 + 20, 300 + 30))
        #expect(volume.isAxisAligned, "a box with no rotation takes the plain box test")
    }

    @Test(.enabled(
        if: Self
            .hasDevice
    )) func aTurnedBoxOrAProjectileZoneBoxTakesTheExactTest() throws {
        var layer = Data()
        layer.appendUInt32(23)
        let scene = try build(pluginData: plugin(
            temporaryRefs: primitiveRefrRecord(
                formID: 0x200, base: 0x100, rotation: SIMD3(0, 0, 0.001),
                primitive: PrimitiveFixture(halfExtents: SIMD3(10, 20, 30), type: .box)
            ) + primitiveRefrRecord(
                formID: 0x201, base: 0x100,
                primitive: PrimitiveFixture(halfExtents: SIMD3(10, 20, 30), type: .box),
                extraFields: ESMFixture.field("XTRI", layer)
            ),
            statRecords: statRecord(formID: 0x100, modelPath: nil)
        ))
        let volumes = scene.triggerVolumes.volumes
        #expect(volumes.count == 2)
        #expect(volumes.allSatisfy { !$0.isAxisAligned })
        #expect(volumes.allSatisfy { $0.margin == TriggerVolume.primitiveMargin })
    }

    /// The plain box test has no empty box, and the exact test makes a small sphere of it.
    @Test(.enabled(if: Self.hasDevice)) func anEmptyPrimitiveIsNoVolumeOrASmallSphere() throws {
        func ref(
            _ formID: UInt32, _ size: SIMD3<Float>, turned: Float = 0,
            type: PlacedReference.PrimitiveType = .box
        ) -> Data {
            primitiveRefrRecord(
                formID: formID, base: 0x100, rotation: SIMD3(0, 0, turned),
                primitive: PrimitiveFixture(halfExtents: size, type: type)
            )
        }
        let scene = try build(pluginData: plugin(
            temporaryRefs: ref(0x200, SIMD3(10, 0, 30)) + ref(0x201, SIMD3(-10, 20, 30))
                + ref(0x202, SIMD3(10, 0, 30), turned: 0.5)
                + ref(0x203, .zero, type: .sphere),
            statRecords: statRecord(formID: 0x100, modelPath: nil)
        ))
        let triggers = scene.triggerVolumes
        #expect(triggers.stats.degenerateVolumeCount == 1)
        #expect(triggers.volumes.map(\.formID) == [FormID(0x201), FormID(0x202), FormID(0x203)])
        let first = try #require(triggers.volumes.first?.bounds)
        #expect(first.max - first.min == SIMD3(20, 40, 60), "a negative side counts by its size")
        let radii = triggers.volumes.dropFirst().map { volume -> Float? in
            guard case let .sphere(radius) = volume.geometry else { return nil }
            return radius
        }
        #expect(radii == [1, 1])
    }

    @Test(.enabled(if: Self.hasDevice)) func placesPrimitiveSphereWithTheStoredRadius() throws {
        let scene = try build(pluginData: plugin(
            temporaryRefs: primitiveRefrRecord(
                formID: 0x200,
                base: 0x100,
                position: SIMD3(0, 0, 50),
                // Vanilla stores one radius in all three axes; the decoder
                // reads .x (PlacedReferenceXPRMRealDataTests).
                primitive: PrimitiveFixture(halfExtents: SIMD3(64, 64, 64), type: .sphere)
            ),
            statRecords: statRecord(formID: 0x100, modelPath: nil)
        ))
        let volume = try #require(scene.triggerVolumes.volumes.first)
        guard case let .sphere(radius) = volume.geometry else {
            Issue.record("XPRM sphere did not become sphere geometry")
            return
        }
        #expect(radius == 64)
        #expect(volume.bounds.min == SIMD3<Float>(-64, -64, -14))
        #expect(!volume.isAxisAligned, "a sphere always takes the exact test")
        #expect(scene.triggerVolumes.stats.primitiveVolumeCount == 1)
    }

    @Test(.enabled(if: Self.hasDevice)) func excludesPortalBoxLineAndNonePrimitives() throws {
        let excluded: [PlacedReference.PrimitiveType] = [.none, .portalBox, .line]
        var refs = Data()
        for (offset, type) in excluded.enumerated() {
            refs += primitiveRefrRecord(
                formID: UInt32(0x200 + offset),
                base: 0x100,
                primitive: PrimitiveFixture(halfExtents: SIMD3(10, 10, 10), type: type)
            )
        }
        let scene = try build(pluginData: plugin(
            temporaryRefs: refs,
            statRecords: statRecord(formID: 0x100, modelPath: nil)
        ))
        #expect(scene.triggerVolumes.volumes.isEmpty)
        #expect(scene.triggerVolumes.stats.excludedPrimitiveCount == 3)
        #expect(scene.triggerVolumes.stats.volumeCount == 0)
    }

    /// The local map's box takes a collision marker on any layer, and no other primitive.
    @Test(.enabled(if: Self.hasDevice)) func onlyACollisionMarkersBoxIsAFixedBody() throws {
        var cameraLayer = Data()
        cameraLayer.appendUInt32(30)
        let box = PrimitiveFixture(halfExtents: SIMD3(10, 20, 30), type: .box)
        let scene = try build(pluginData: plugin(
            temporaryRefs: primitiveRefrRecord(
                formID: 0x200, base: 0x21, primitive: box,
                extraFields: ESMFixture.field("XTRI", cameraLayer)
            ) + primitiveRefrRecord(
                formID: 0x201, base: 0x100, position: SIMD3(500, 0, 0), primitive: box
            ),
            statRecords: statRecord(formID: 0x21, modelPath: nil)
                + statRecord(formID: 0x100, modelPath: nil)
        ))
        #expect(scene.staticCollision.fixedBodyBounds?.max == SIMD3(10, 20, 30))
    }

    /// docs/skyrim/world/activation-pick.md#clickable-volumes
    @Test(.enabled(if: Self.hasDevice)) func onlyATurnedBoxOnAPickedLayerIsClickable() throws {
        let box = PrimitiveFixture(halfExtents: SIMD3(10, 20, 30), type: .box)
        func ref(_ formID: UInt32, layer: UInt32?, turned: Float = 1) -> Data {
            var data = Data()
            layer.map { data.appendUInt32($0) }
            return primitiveRefrRecord(
                formID: formID, base: 0x100, rotation: SIMD3(0, 0, turned), primitive: box,
                extraFields: layer == nil ? Data() : ESMFixture.field("XTRI", data)
            )
        }
        let scene = try build(pluginData: plugin(
            temporaryRefs: ref(0x200, layer: 15) + ref(0x201, layer: 15, turned: 0)
                + ref(0x202, layer: nil) + ref(0x203, layer: 49),
            statRecords: statRecord(formID: 0x100, modelPath: nil)
        ))
        #expect(scene.pickVolumes.shapes.map(\.reference) == [FormID(0x200)])
        #expect(scene.pickVolumes.shapes.first?.layer == 15)
        #expect(scene.drawnReferences[0x200]?.isEmpty == true, "it draws nothing")
    }

    /// The pick meets a mesh body on layer 15, which blocks no one.
    @Test(.enabled(if: Self.hasDevice), arguments: [(UInt8(15), 1), (12, 0)])
    func aMeshBodyThatBlocksNoOneIsPickedByItsLayer(layer: UInt8, count: Int) throws {
        try writeLooseFile("meshes/arch/click.nif", rigidBodyNIF(layer: layer))
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(formID: 0x201, base: 0x101),
            statRecords: statRecord(formID: 0x101, modelPath: "arch\\click.nif")
        ))
        #expect(scene.staticCollision.shapes.isEmpty)
        #expect(scene.pickVolumes.shapes.count == count)
    }

    @Test(.enabled(if: Self.hasDevice)) func excludesRoomMarkerBoxes() throws {
        let scene = try build(pluginData: plugin(
            temporaryRefs: primitiveRefrRecord(
                formID: 0x200,
                base: 0x1F,
                primitive: PrimitiveFixture(halfExtents: SIMD3(10, 10, 10), type: .box)
            ),
            statRecords: statRecord(formID: 0x1F, modelPath: nil)
        ))
        #expect(scene.triggerVolumes.volumes.isEmpty)
        #expect(scene.triggerVolumes.stats.excludedPrimitiveCount == 1)
    }

    @Test(.enabled(if: Self.hasDevice)) func buildsNoTriggerVolumesWithoutEitherSource() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(formID: 0x200, base: 0x100),
            statRecords: statRecord(formID: 0x100, modelPath: "arch\\solid.nif")
        ))
        #expect(scene.triggerVolumes.volumes.isEmpty)
        #expect(scene.triggerVolumes.stats == TriggerVolumeStats())
        #expect(scene.staticCollision.stats.shapeCount == 1)
    }

    // MARK: - Phantoms of placed NIFs

    @Test(.enabled(if: Self.hasDevice))
    func routesPhantomsOutOfStaticCollision() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        try writeLooseFile("meshes/arch/trigger.nif", triggerCollisionNIF())
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(formID: 0x200, base: 0x100)
                + refrRecord(formID: 0x201, base: 0x101, position: SIMD3(500, 0, 0)),
            statRecords: statRecord(formID: 0x100, modelPath: "arch\\solid.nif")
                + statRecord(formID: 0x101, modelPath: "arch\\trigger.nif")
        ))
        // The solid body is the only one that stays physical.
        #expect(scene.staticCollision.stats.shapeCount == 1)
        #expect(scene.staticCollision.shapes.map(\.reference) == [FormID(0x200)])
        let volume = try #require(scene.triggerVolumes.volumes.first)
        #expect(scene.triggerVolumes.volumes.count == 1)
        #expect(volume.formID == FormID(0x201))
        #expect(volume.reference == .plugin(name: "skyrim.esm", objectID: 0x201))
        #expect(scene.triggerVolumes.stats.meshVolumeCount == 1)
        // Sphere of Havok radius 1 placed at x = 500.
        let radius = NIFCollisionModel.havokToEngineScale
        #expect(abs(volume.bounds.min.x - (500 - radius)) < 0.01)
    }

    @Test(.enabled(if: Self.hasDevice))
    func aRigidBodyOnTheTriggerLayerIsFilteredAndSendsNothing() throws {
        try writeLooseFile("meshes/arch/trigger.nif", triggerRigidBodyNIF())
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(formID: 0x201, base: 0x101),
            statRecords: statRecord(formID: 0x101, modelPath: "arch\\trigger.nif")
        ))
        #expect(scene.staticCollision.stats.bodyCount == 1)
        #expect(scene.staticCollision.stats.filteredBodyCount == 1)
        #expect(scene.staticCollision.stats.shapeCount == 0)
        #expect(scene.triggerVolumes.volumes.isEmpty)
    }

    // MARK: - Fixtures

    struct PrimitiveFixture {
        let halfExtents: SIMD3<Float>
        let type: PlacedReference.PrimitiveType
    }

    /// A REFR carrying an XPRM payload, which `refrRecord` cannot express.
    /// Layout: float[3] bounds, float[3] color, float unknown, uint32 type
    /// (docs/skyrim/formats/placed-references.md).
    func primitiveRefrRecord(
        formID: UInt32,
        base: UInt32,
        position: SIMD3<Float> = .zero,
        rotation: SIMD3<Float> = .zero,
        scale: Float? = nil,
        primitive: PrimitiveFixture,
        extraFields: Data = Data()
    ) -> Data {
        var name = Data()
        name.appendUInt32(base)
        var fields = ESMFixture.field("NAME", name)
        var data = Data()
        for value in [position.x, position.y, position.z, rotation.x, rotation.y, rotation.z] {
            data.appendFloat32(value)
        }
        fields += ESMFixture.field("DATA", data)
        if let scale {
            var xscl = Data()
            xscl.appendFloat32(scale)
            fields += ESMFixture.field("XSCL", xscl)
        }
        var xprm = Data()
        for value in [
            primitive.halfExtents.x, primitive.halfExtents.y, primitive.halfExtents.z,
            1, 0, 0, 0.15
        ] {
            xprm.appendFloat32(value)
        }
        xprm.appendUInt32(primitive.type.rawValue)
        fields += ESMFixture.field("XPRM", xprm)
        fields += extraFields
        return ESMFixture.record("REFR", formID: formID, data: fields)
    }

    /// Collision-only NIF with one shape phantom on SkyrimLayer 12, the trigger layer.
    func triggerCollisionNIF() -> Data {
        NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(collisionRef: 1)
            )),
            .init("bhkSPCollisionObject", NIFCollisionFixture.collisionObject(body: 2)),
            .init("bhkSimpleShapePhantom", NIFBlockFixture.shapePhantom(
                shape: 3, layer: 12, translation: .zero
            )),
            .init("bhkSphereShape", NIFCollisionFixture.sphere(radius: 1))
        ])
    }

    /// As `triggerCollisionNIF`, with a rigid body in the phantom's place.
    func triggerRigidBodyNIF() -> Data {
        rigidBodyNIF(layer: 12)
    }

    func rigidBodyNIF(layer: UInt8) -> Data {
        NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(collisionRef: 1)
            )),
            .init("bhkCollisionObject", NIFCollisionFixture.collisionObject(body: 2)),
            .init("bhkRigidBody", NIFCollisionFixture.rigidBody(
                shape: 3, worldLayer: layer, rigidLayer: layer
            )),
            .init("bhkSphereShape", NIFCollisionFixture.sphere(radius: 1))
        ])
    }
}

/// Trigger queries across resident cells. No Metal: scenes are built directly
/// from placed volumes.
@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct TriggerVolumeCompositionTests {
    private func volume(_ objectID: UInt32, at center: SIMD3<Float>) throws -> TriggerVolume {
        try #require(TriggerVolume.placed(
            reference: .plugin(name: "skyrim.esm", objectID: objectID),
            formID: FormID(objectID),
            transform: MatrixMath.translation(center),
            geometry: .box(halfExtents: SIMD3(repeating: 50))
        ))
    }

    private func scene(_ triggers: TriggerVolumeSet) -> CellScene {
        CellScene(
            renderScene: RenderScene(instances: []),
            summary: CellLoadSummary(
                cellName: "trigger-test",
                gridX: 0,
                gridY: 0,
                totalRefCount: 0,
                drawnRefCount: 0,
                unsupportedBaseSkipCount: 0,
                markerSkipCount: 0,
                modelFailureSkipCount: 0,
                malformedRefSkipCount: 0,
                modelCount: 0,
                textureCount: 0,
                missingTextureCount: 0
            ),
            bounds: nil,
            triggerVolumes: triggers
        )
    }

    private func composition() throws -> CellSceneComposition {
        var composition = CellSceneComposition()
        for x in Int32(0) ... 1 {
            let coordinate = CellCoordinate(x: x, y: 0)
            var stats = TriggerVolumeStats()
            stats.primitiveVolumeCount = 1
            try composition.setCell(
                scene(TriggerVolumeSet(
                    location: .exterior(coordinate),
                    volumes: [volume(UInt32(0x200 + x), at: SIMD3(Float(x) * 1000, 0, 0))],
                    stats: stats
                )),
                at: coordinate
            )
        }
        return composition
    }

    @Test func queriesEveryResidentCellInCoordinateOrder() throws {
        let composition = try composition()
        let all = ModelBounds(
            min: SIMD3(repeating: -5000), max: SIMD3(repeating: 5000)
        )
        #expect(composition.triggerCandidates(overlapping: all).map(\.formID)
            == [FormID(0x200), FormID(0x201)])
        #expect(composition.triggerStats().primitiveVolumeCount == 2)
        #expect(composition.triggerStats().volumeCount == 2)
    }

    @Test func findsOnlyTheVolumeTheCapsuleStandsIn() throws {
        let composition = try composition()
        let inside = composition.triggerVolumes(
            intersecting: .standard, at: SIMD3(1000, 0, 0)
        )
        #expect(inside.map(\.formID) == [FormID(0x201)])
        let outside = composition.triggerVolumes(
            intersecting: .standard, at: SIMD3(500, 0, 0)
        )
        #expect(outside.isEmpty)
    }
}
