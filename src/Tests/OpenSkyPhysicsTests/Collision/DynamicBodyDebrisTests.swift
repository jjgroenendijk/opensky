// Thrown debris among the loose bodies: what it meets, and what it is left out of.
// Rules: docs/skyrim/formats/explosions.md#debr.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct DynamicBodyDebrisTests {
    private static let cell = CellSceneLocation.interior(FormID(0x10))
    private static let crate = ReferenceKey.generated(1)
    private static let everywhere = ModelBounds(
        min: SIMD3(repeating: -1000), max: SIMD3(repeating: 1000)
    )

    private static func definition(
        layer: UInt8 = DynamicBodyDefinition.clutterLayer
    ) -> DynamicBodyDefinition {
        let half = SIMD3<Float>(repeating: 10)
        return DynamicBodyDefinition(
            volumes: [
                DynamicCollisionVolume.box(halfExtents: half)
                    ?? .radial(first: .zero, second: .zero, radius: 10)
            ],
            mass: 20,
            colliderShapes: [DynamicBodyColliderShape(
                transform: matrix_identity_float4x4, geometry: .box(halfExtents: half),
                material: nil
            )],
            collisionLayer: layer
        )
    }

    /// A crate asleep on the floor.
    private static func worldWithCrate() -> DynamicBodyWorld {
        var world = DynamicBodyWorld()
        world.setCell(cell, placements: [DynamicBodyPlacement(
            key: crate, reference: FormID(0x200), definition: definition(),
            originPosition: SIMD3(0, 0, 10), orientation: .identityRotation
        )])
        world.bodies[0].isSleeping = true
        return world
    }

    private static func add(
        to world: inout DynamicBodyWorld, at position: SIMD3<Float>,
        layer: UInt8 = DynamicBodyDefinition.clutterLayer, group: UInt16 = 0
    ) -> ReferenceKey {
        var made = definition(layer: layer)
        made.collisionGroup = group
        return world.addDebris(made, at: (position, .identityRotation), in: cell)
    }

    private static func run(_ world: inout DynamicBodyWorld, steps: Int) {
        let floor = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()])
        )
        for _ in 0 ..< steps {
            world.advance(by: PhysicsStep.fixedTimeStep, world: floor)
        }
    }

    @Test func aMovingPiecePushesTheLooseObjectItMeets() throws {
        var world = Self.worldWithCrate()
        let piece = Self.add(to: &world, at: SIMD3(-60, 0, 10))
        let center = try #require(world.body(for: piece)?.position)
        world.applyImpulse(SIMD3(20 * 400, 0, 0), at: center, to: piece)
        Self.run(&world, steps: 120)
        #expect(try #require(world.body(for: Self.crate)).position.x > 1)
    }

    /// Every piece starts at the same point, and the contacts push them apart.
    @Test func piecesThatStartAtOnePointEndApart() throws {
        var world = DynamicBodyWorld()
        let first = Self.add(to: &world, at: SIMD3(0, 0, 60))
        let second = Self.add(to: &world, at: SIMD3(0, 0, 60))
        // Each piece faces its own way.
        world.bodies[1].orientation = simd_quatf(angle: 0.7, axis: SIMD3(0, 0, 1))
        Self.run(&world, steps: 600)
        let gap = try simd_distance(
            #require(world.body(for: first)).position, #require(world.body(for: second)).position
        )
        #expect(gap > 15, "\(gap) units apart")
    }

    @Test func onlyBodiesOfOneGroupPassThroughEachOther() throws {
        var world = DynamicBodyWorld()
        let low = Self.add(to: &world, at: SIMD3(0, 0, 10), group: 3)
        let twin = Self.add(to: &world, at: SIMD3(0, 0, 100), group: 3)
        let under = Self.add(to: &world, at: SIMD3(300, 0, 10), group: 3)
        let other = Self.add(to: &world, at: SIMD3(300, 0, 100), group: 4)
        Self.run(&world, steps: 240)
        func height(_ key: ReferenceKey) throws -> Float {
            try #require(world.body(for: key)).position.z
        }
        #expect(try abs(height(low) - height(twin)) < 3, "both lie on the floor")
        #expect(try height(other) - height(under) > 10, "one lies on the other")
    }

    @Test func smallDebrisMeetsNoCharacterAndLargeDebrisBlocks() {
        #expect(!Self.definition(layer: 19).meetsCharacters)
        #expect(!Self.definition(layer: 19).carriesCharacters)
        #expect(Self.definition(layer: 20).blocksCharacters)
        var world = DynamicBodyWorld()
        let small = Self.add(to: &world, at: SIMD3(0, 0, 10), layer: 19)
        #expect(world.characterShapes(overlapping: Self.everywhere).isEmpty)
        #expect(world.placedShapes(overlapping: Self.everywhere).count == 1)
        world.push(
            capsule: .standard, feetPosition: SIMD3(-10, 0, 0), velocity: SIMD3(200, 0, 0)
        )
        #expect(world.body(for: small)?.linearVelocity == .zero, "nobody shoves it")
        _ = Self.add(to: &world, at: SIMD3(100, 0, 10), layer: 20)
        #expect(world.characterShapes(overlapping: Self.everywhere).count == 1)
    }

    @Test func debrisStaysOutOfTheSaveTheDrawingAndTheRebuild() {
        var world = Self.worldWithCrate()
        let piece = Self.add(to: &world, at: SIMD3(200, 0, 60))
        #expect(world.referenceBodies.map(\.key) == [Self.crate])
        Self.run(&world, steps: 600)
        #expect(world.body(for: piece)?.isSleeping == true)
        #expect(!world.drainSettledTransforms().map(\.key).contains(piece))
        #expect(world.instanceDeltas[0] == nil)
        world.setCell(Self.cell, placements: [], sequence: 2)
        #expect(world.bodies.map(\.key) == [piece], "a rebuild keeps it")
        world.removeCell(Self.cell)
        #expect(world.bodies.isEmpty)
    }

    @Test func outdoorDebrisOwnsNoDrawnReference() {
        var world = DynamicBodyWorld()
        _ = world.addDebris(
            Self.definition(), at: (.zero, .identityRotation), in: .exterior(CellCoordinate(
                x: 0,
                y: 0
            ))
        )
        #expect(world.exteriorDrawOwnership.isEmpty)
    }
}
