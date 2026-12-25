// What a floating body does at the surface: it bobs, a long one tips, and the parts of a
// character float or sink (docs/skyrim/physics/water-physics.md#floating-bodies).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct WaterBuoyancyRulesTests {
    private static let unit = WaterBuoyancy.havokScale
    private static let level = simd_quatf(angle: 0, axis: SIMD3(0, 0, 1))
    private static let gravity = SIMD3<Float>(0, 0, -PhysicsStep.gravity)

    /// A plank 80 long, 8 wide, and 16 high.
    private static func plank(buoyancy: Float) throws -> DynamicBody {
        let volume = try #require(DynamicCollisionVolume.box(halfExtents: SIMD3(40, 4, 8)))
        var definition = DynamicBodyDefinition(volumes: [volume], mass: 10)
        definition.buoyancy = buoyancy
        return DynamicBody(
            key: .generated(1), reference: FormID(0x100), cell: .interior(FormID(0x10)),
            definition: definition, originPosition: .zero, orientation: level
        )
    }

    private static func lake(surface: Float) -> DynamicStepWorld {
        DynamicStepWorld(water: DynamicWaterWorld(
            sample: { _ in WaterReading(surface: surface) }, player: nil
        ))
    }

    @Test func aBodyAtTheSurfaceKeepsItsSlowVerticalSpeed() {
        #expect(!WaterBuoyancy.dampsVertically(fill: 1, buoyancy: 2, verticalSpeed: -60))
        #expect(WaterBuoyancy.dampsVertically(fill: 1, buoyancy: 2, verticalSpeed: 80))
        #expect(WaterBuoyancy.dampsVertically(fill: 1.3, buoyancy: 2, verticalSpeed: 0))
        #expect(WaterBuoyancy.dampsVertically(fill: 1, buoyancy: 0, verticalSpeed: 0))
    }

    /// The speed before this step's gravity decides, so a body that hangs at the surface
    /// keeps its speed in the solver too.
    @Test func theSolverReadsTheSpeedBeforeGravity() {
        let step = WaterBodyStep(gravity: Self.gravity, verticalSpeed: 50, isFree: false)
        var body = DynamicBodyScene.cube(key: .generated(1), center: .zero)
        var definition = body.definition
        definition.buoyancy = 2
        body = DynamicBody(
            key: body.key, reference: body.reference, cell: .interior(FormID(0x10)),
            definition: definition, originPosition: .zero, orientation: Self.level
        )
        body.linearVelocity = SIMD3(0, 0, 50) + Self.gravity / 120
        WaterBuoyancy.apply(
            to: &body, immersion: WaterImmersion(fill: 0.4, current: .zero), step: step,
            dt: 1.0 / 120
        )
        #expect(abs(body.linearVelocity.z - 50) < 0.01)
    }

    @Test func aLongBodyIsPushedAlongItsOwnShortestAxis() throws {
        let size = SIMD3<Float>(1, 0.2, 0.4) * Self.unit
        let offset = try #require(WaterBuoyancy.pushOffset(size: size, orientation: Self.level))
        #expect(simd_distance(offset, SIMD3(0, -0.5 * Self.unit, 0)) < 0.01)
        let turned = try #require(WaterBuoyancy.pushOffset(
            size: size, orientation: simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1))
        ))
        #expect(simd_distance(turned, SIMD3(0.5 * Self.unit, 0, 0)) < 0.01)
        #expect(WaterBuoyancy.pushOffset(size: .one, orientation: Self.level) == nil)
    }

    /// The box is 16 high from -8, so a surface at 1.76 fills it to 0.6 and one at 5 to 0.94.
    @Test(arguments: [(surface: Float(1.76), tips: true), (surface: Float(5), tips: false)])
    func aFloatingPlankTipsWhileItIsHalfDeep(surface: Float, tips: Bool) throws {
        var bodies = try [Self.plank(buoyancy: 2)]
        DynamicBodySolver.step(
            bodies: &bodies, world: Self.lake(surface: surface), dt: PhysicsStep.fixedTimeStep
        )
        #expect((simd_length(bodies[0].angularVelocity) > 0) == tips)
        #expect(!bodies[0].hasContacts)
    }

    @Test func aPlankThatTouchesSomethingDoesNotTip() throws {
        var body = try Self.plank(buoyancy: 2)
        body.hasContacts = true
        var bodies = [body]
        DynamicBodySolver.step(
            bodies: &bodies, world: Self.lake(surface: 1.76), dt: PhysicsStep.fixedTimeStep
        )
        #expect(bodies[0].angularVelocity == .zero)
    }

    @Test func aBodyOnTheFloorHasContacts() {
        let world = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()])
        )
        var bodies = [DynamicBodyScene.cube(key: .generated(1), center: SIMD3(0, 0, 9.5))]
        DynamicBodyScene.run(bodies: &bodies, world: world, steps: 2)
        #expect(bodies[0].hasContacts)
    }

    @Test func theTrunkFloatsAndTheHandsSink() {
        for part in [nil, 0, 1, 5, 8, 11, 14, 23] as [UInt8?] {
            #expect(WaterBuoyancy.share(ofPart: part) == 1)
        }
        for part in [6, 7, 9, 10, 12, 13, 15, 16, 22] as [UInt8] {
            #expect(WaterBuoyancy.share(ofPart: part) == -0.3)
        }
        for part in 17 ... 21 {
            #expect(WaterBuoyancy.share(ofPart: UInt8(part)) == 0)
        }
    }

    private static let skin = HavokMaterialHash.value(ofMaterialName: "Skin")

    private static func materials(buoyancy: Float) -> MaterialTypeIndex {
        MaterialTypeIndex(
            materials: [MaterialType(
                formID: FormID(0x50), materialName: "Skin", buoyancy: buoyancy
            )],
            landTextureMaterials: [:]
        )
    }

    private static func ragdollBuoyancies(material: Float) throws -> [Float] {
        let names = ["Trunk", "Hand", "Shield"]
        let model = RagdollSkeletonFixture.model(
            boneNames: names,
            filters: [4, 9, 18].map { NIFCollisionFilter(layer: 8, flags: $0, group: 0) },
            materials: [skin, skin, skin]
        )
        let definition = try #require(RagdollDefinition(
            model: model, boneNames: names,
            bindMatrices: RagdollSkeletonFixture.bindMatrices(count: 3),
            materials: materials(buoyancy: material)
        ))
        return definition.bones.map(\.body.buoyancy)
    }

    @Test func aRagdollTakesTheShareOfEachBodyPart() throws {
        let floating = try Self.ragdollBuoyancies(material: 2)
        #expect(zip(floating, [2, -0.6, 0]).allSatisfy { abs($0 - $1) < 0.0001 })
        #expect(try Self.ragdollBuoyancies(material: -1) == [-1, -1, -1])
    }

    @Test func severalShapesFloatByTheirMean() throws {
        let model = RagdollSkeletonFixture.model(
            boneNames: ["One", "Two"], materials: [Self.skin, nil]
        )
        let definition = try #require(DynamicBodyDefinition(
            bodies: model.bodies, referenceScale: 1, materials: Self.materials(buoyancy: 3),
            forcesSimulation: true
        ))
        #expect(definition.buoyancy == 1.5)
    }

    @Test func aRagdollComesUpByItsTrunk() {
        let depth: Float = -200
        let bodies = [Float(1.5), -0.45].enumerated().map { index, buoyancy in
            let bone = RagdollFixture.bone(center: .zero)
            var definition = bone.definition
            definition.buoyancy = buoyancy
            return DynamicBody(
                key: bone.key, reference: bone.reference, cell: .interior(FormID(0x10)),
                definition: definition,
                originPosition: SIMD3(
                    Float(index) * RagdollFixture.boneHalfLength * 2, 0, depth
                ),
                orientation: Self.level
            )
        }
        var ragdoll = RagdollInstance(
            definition: RagdollFixture.definition(
                boneCount: 2, joints: [RagdollFixture.joint(bodyA: 0, bodyB: 1, limits: .point)]
            ),
            bodies: bodies
        )
        let world = Self.lake(surface: 0)
        for _ in 0 ..< 60 {
            _ = ragdoll.step(world: world, dt: PhysicsStep.fixedTimeStep)
        }
        #expect(ragdoll.bodies[0].position.z > depth + 5)
        #expect(ragdoll.bodies[0].position.z > ragdoll.bodies[1].position.z)
    }
}
