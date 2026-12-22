// Where a body goes in a cell build: the movable half of a NIF goes to the
// dynamic world. A positive mass decides, not the motion byte alone.

import Metal
@testable import OpenSkyCells
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyRendering
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

extension CellSceneBuilderTests {
    /// Mass 12 kg: a barrel, not a wall.
    private static var movableDynamics: NIFCollisionFixture.Dynamics {
        var dynamics = NIFCollisionFixture.Dynamics()
        dynamics.mass = 12
        dynamics.friction = 0.6
        dynamics.restitution = 0.3
        dynamics.linearDamping = 0.1
        dynamics.angularDamping = 0.05
        return dynamics
    }

    @Test(.enabled(if: Self.hasDevice))
    func aMovableBodyLeavesTheStaticSetAndJoinsTheDynamicWorld() throws {
        try writeLooseFile(
            "meshes/clutter/barrel.nif",
            Self.clutterNIF(motionSystem: 3, dynamics: Self.movableDynamics)
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(
                    formID: 0x200, base: 0x100, position: SIMD3(100, 200, 300)
                ),
                modelBaseRecords: ["MSTT": modelBaseRecord(
                    type: "MSTT", formID: 0x100, modelPath: "clutter\\barrel.nif"
                )]
            ),
            device: device
        )
        builder.simulatesDynamicBodies = true

        let scene = try builder.buildScene(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )

        #expect(scene.staticCollision.shapes.isEmpty)
        #expect(scene.dynamicBodies.count == 1)
        let body = try #require(scene.dynamicBodies.first)
        #expect(body.reference == FormID(0x200))
        #expect(body.originPosition == SIMD3(100, 200, 300))
        #expect(body.definition.mass == 12)
        #expect(abs(body.definition.friction - 0.6) < 1e-5)
        #expect(abs(body.definition.restitution - 0.3) < 1e-5)
        // The sphere's radius converts out of Havok metres like every other
        // length in this format layer.
        #expect(abs(body.definition.boundingRadius - NIFCollisionModel.havokToEngineScale) < 0.01)
    }

    /// The draw list must find the reference again, because the baked matrix
    /// is wrong once the solver moves it. Other placements keep zero, so the
    /// substitution costs them nothing.
    @Test(.enabled(if: Self.hasDevice))
    func asimulatedReferenceTagsTheDrawInstancesItPlaces() throws {
        try writeLooseFile(
            "meshes/clutter/barrel.nif",
            drawableClutterNIF(dynamics: Self.movableDynamics)
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(
                    formID: 0x200, base: 0x100, position: SIMD3(100, 200, 300)
                ),
                modelBaseRecords: ["MSTT": modelBaseRecord(
                    type: "MSTT", formID: 0x100, modelPath: "clutter\\barrel.nif"
                )]
            ),
            device: device
        )
        builder.simulatesDynamicBodies = true

        let simulated = try builder.buildScene(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )

        let tagged = Self.drawInstances(of: simulated).map(\.referenceFormID)
        #expect(!tagged.isEmpty)
        #expect(tagged.allSatisfy { $0 == 0x200 })

        // The same cell built without the routing draws the same geometry with
        // nothing to substitute, because nothing simulates it.
        builder.simulatesDynamicBodies = false
        let unsimulated = try builder.buildScene(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )
        #expect(Self.drawInstances(of: unsimulated).allSatisfy { $0.referenceFormID == 0 })
    }

    private static func drawInstances(of scene: CellScene) -> [DrawInstance] {
        (scene.renderScene.opaque + scene.renderScene.alphaTested).flatMap(\.instances)
    }

    /// The census finding that the motion byte alone does not separate movable
    /// from static: a body without mass takes its motion from its layer.
    @Test(.enabled(if: Self.hasDevice))
    func aMasslessBodyStaysStaticWhateverItsMotionSystemSays() throws {
        try writeLooseFile(
            "meshes/clutter/wall.nif",
            Self.clutterNIF(motionSystem: 1, dynamics: NIFCollisionFixture.Dynamics())
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100),
                statRecords: statRecord(formID: 0x100, modelPath: "clutter\\wall.nif")
            ),
            device: device
        )
        builder.simulatesDynamicBodies = true

        let scene = try builder.buildScene(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )

        #expect(scene.dynamicBodies.isEmpty)
        #expect(scene.staticCollision.stats.shapeCount == 1)
        #expect(scene.staticCollision.fixedBodyBounds != nil)
    }

    /// A static never moves, even where its mesh carries a simulated body, such as
    /// wall-mounted antlers.
    @Test(.enabled(if: Self.hasDevice))
    func aStaticBaseKeepsItsSimulatedBodyFixed() throws {
        try writeLooseFile(
            "meshes/clutter/antlers.nif",
            Self.clutterNIF(motionSystem: 3, dynamics: Self.movableDynamics, bsxFlags: 0x2)
        )
        try writeLooseFile(
            "meshes/clutter/bare.nif",
            Self.clutterNIF(motionSystem: 3, dynamics: Self.movableDynamics)
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100),
                statRecords: statRecord(formID: 0x100, modelPath: "clutter\\antlers.nif")
            ),
            device: device
        )
        builder.simulatesDynamicBodies = true
        var bare = CellCollisionPlacement(
            reference: FormID(0x201), modelPath: "clutter\\bare.nif",
            transform: matrix_identity_float4x4
        )
        bare.isStatic = true
        #expect(builder.collisionBuilder.buildCollisionProducts(
            placements: [bare], location: .exterior(CellCoordinate(x: 6, y: -2))
        ).collision.fixedBodyBounds == nil, "a static without the Havok flag fixes nothing")

        let scene = try builder.buildScene(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )

        #expect(scene.dynamicBodies.isEmpty)
        #expect(scene.staticCollision.stats.shapeCount == 1)
        #expect(scene.staticCollision.fixedBodyBounds != nil)
    }

    /// A collision-only build has no runtime reference index behind it, so a
    /// body has no key to be registered under and stays static rather than
    /// being dropped from the world entirely.
    @Test(.enabled(if: Self.hasDevice))
    func aReferenceWithNoRuntimeKeyKeepsItsStaticShapes() throws {
        try writeLooseFile(
            "meshes/clutter/barrel.nif",
            Self.clutterNIF(motionSystem: 3, dynamics: Self.movableDynamics)
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100),
                modelBaseRecords: ["MSTT": modelBaseRecord(
                    type: "MSTT", formID: 0x100, modelPath: "clutter\\barrel.nif"
                )]
            ),
            device: device
        )
        builder.simulatesDynamicBodies = true

        let collision = try builder.collisionBuilder.buildStaticCollision(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )

        #expect(collision.stats.shapeCount == 1)
    }

    /// `SetMotionType`: a keyframed body with mass simulates once made dynamic, and a
    /// movable one stays in the static set once made keyframed.
    @Test(.enabled(if: Self.hasDevice))
    func aScriptedMotionTypeOverridesTheModels() throws {
        try writeLooseFile(
            "meshes/clutter/rock.nif",
            Self.clutterNIF(motionSystem: 4, dynamics: Self.movableDynamics)
        )
        try writeLooseFile(
            "meshes/clutter/barrel.nif",
            Self.clutterNIF(motionSystem: 3, dynamics: Self.movableDynamics)
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100),
                modelBaseRecords: ["MSTT": modelBaseRecord(
                    type: "MSTT", formID: 0x100, modelPath: "clutter\\rock.nif"
                )]
            ),
            device: device
        )
        builder.simulatesDynamicBodies = true
        let build = { (path: String, motionType: ReferenceMotionType?) in
            var placement = CellCollisionPlacement(
                reference: FormID(0x200), modelPath: path,
                transform: matrix_identity_float4x4, key: .generated(1)
            )
            placement.motionType = motionType
            return builder.collisionBuilder.buildCollisionProducts(
                placements: [placement], location: .exterior(CellCoordinate(x: 6, y: -2))
            )
        }

        #expect(build("clutter\\rock.nif", nil).dynamicBodies.isEmpty)
        #expect(build("clutter\\rock.nif", .dynamic).dynamicBodies.count == 1)
        #expect(build("clutter\\barrel.nif", nil).dynamicBodies.count == 1)
        let held = build("clutter\\barrel.nif", .keyframed)
        #expect(held.dynamicBodies.isEmpty)
        #expect(held.collision.stats.shapeCount == 1)
        #expect(held.collision.fixedBodyBounds == nil, "the body has mass, so it is not fixed")
        let fixed = build("clutter\\barrel.nif", .fixed)
        #expect(fixed.dynamicBodies.isEmpty)
        #expect(build("clutter\\rock.nif", nil).collision.fixedBodyBounds == nil)
    }

    /// The map's box takes a body without mass, but not after a script set its motion type.
    @Test(.enabled(if: Self.hasDevice))
    func aScriptedMotionTypeLeavesTheFixedBox() throws {
        try writeLooseFile(
            "meshes/clutter/wall.nif",
            Self.clutterNIF(motionSystem: 5, dynamics: NIFCollisionFixture.Dynamics())
        )
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100),
                statRecords: statRecord(formID: 0x100, modelPath: "clutter\\wall.nif")
            ),
            device: device
        )
        var placement = CellCollisionPlacement(
            reference: FormID(0x200), modelPath: "clutter\\wall.nif",
            transform: matrix_identity_float4x4
        )
        let location = CellSceneLocation.exterior(CellCoordinate(x: 6, y: -2))
        let fixed = builder.collisionBuilder.buildCollisionProducts(
            placements: [placement], location: location
        )
        #expect(fixed.collision.fixedBodyBounds != nil)
        placement.hasScriptedMotion = true
        placement.motionType = .keyframed
        let scripted = builder.collisionBuilder.buildCollisionProducts(
            placements: [placement], location: location
        )
        #expect(scripted.collision.fixedBodyBounds == nil)
        placement.motionType = .fixed
        let scriptedFixed = builder.collisionBuilder.buildCollisionProducts(
            placements: [placement], location: location
        )
        #expect(scriptedFixed.collision.fixedBodyBounds != nil)
        placement.motionType = .dynamic
        let moving = builder.collisionBuilder.buildCollisionProducts(
            placements: [placement], location: location
        )
        #expect(moving.collision.fixedBodyBounds != nil, "a body without mass never moves")
        placement.isAttached = true
        let attached = builder.collisionBuilder.buildCollisionProducts(
            placements: [placement], location: location
        )
        #expect(attached.collision.fixedBodyBounds == nil)
    }

    /// The same movable body with geometry hanging off the node, because the
    /// claim under test is about what the *draw* list carries and a
    /// collision-only fixture places nothing to draw.
    private func drawableClutterNIF(
        dynamics: NIFCollisionFixture.Dynamics
    ) -> Data {
        NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(collisionRef: 2),
                children: [1]
            )),
            .init("BSTriShape", NIFFixture.bsTriShape(
                shaderPropertyRef: 5,
                attributes: Self.staticAttributes,
                strideDwords: Self.staticStrideDwords,
                vertexRecords: [
                    SIMD3<Float>(0, 0, 0),
                    SIMD3<Float>(16, 0, 0),
                    SIMD3<Float>(0, 16, 16)
                ].map(vertexRecord(position:)),
                triangles: [0, 1, 2]
            )),
            .init("bhkCollisionObject", NIFCollisionFixture.collisionObject(body: 3)),
            .init("bhkRigidBody", NIFCollisionFixture.rigidBody(
                shape: 4, motionSystem: 3, dynamics: dynamics
            )),
            .init("bhkSphereShape", NIFCollisionFixture.sphere(radius: 1)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ])
    }

    private static func clutterNIF(
        motionSystem: UInt8,
        dynamics: NIFCollisionFixture.Dynamics,
        bsxFlags: UInt32 = 0
    ) -> Data {
        NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(extraDataRefs: [4], collisionRef: 1)
            )),
            .init("bhkCollisionObject", NIFCollisionFixture.collisionObject(body: 2)),
            .init("bhkRigidBody", NIFCollisionFixture.rigidBody(
                shape: 3, motionSystem: motionSystem, dynamics: dynamics
            )),
            .init("bhkSphereShape", NIFCollisionFixture.sphere(radius: 1)),
            .init("BSXFlags", NIFBlockFixture.extraData(NIFBlockFixture.uint32(bsxFlags)))
        ])
    }
}
