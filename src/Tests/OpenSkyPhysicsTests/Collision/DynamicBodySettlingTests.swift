// Bodies settle behind a loading screen (docs/skyrim/physics/rest.md).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct DynamicBodySettlingTests {
    private static let cup = ReferenceKey.generated(1)
    private static let lamp = ReferenceKey.generated(2)
    private static let cell = CellSceneLocation.interior(FormID(0x10))
    private static var floor: DynamicStepWorld {
        DynamicStepWorld(staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()]))
    }

    private static func placement(
        _ key: ReferenceKey, at place: SIMD3<Float>, skips: Bool = false
    ) throws -> DynamicBodyPlacement {
        let box = try #require(DynamicCollisionVolume.box(halfExtents: SIMD3(repeating: 10)))
        var definition = DynamicBodyDefinition(volumes: [box], mass: 5)
        definition.skipsSettling = skips
        return DynamicBodyPlacement(
            key: key, reference: FormID(0x200), definition: definition, originPosition: place,
            orientation: .identityRotation
        )
    }

    @Test func theWorldWaitsUntilItIsWholeAndThenRests() throws {
        var world = DynamicBodyWorld()
        try world.setCell(Self.cell, placements: [
            Self.placement(Self.cup, at: SIMD3(0, 0, 40)),
            Self.placement(Self.lamp, at: SIMD3(100, 0, 60), skips: true)
        ])
        world.beginArrival()
        let waits = world.advanceArrival(isWorldWhole: false, in: Self.floor)
        #expect(waits)
        #expect(world.body(for: Self.cup)?.position.z == 40)

        let settles = world.advanceArrival(isWorldWhole: true, in: Self.floor)
        #expect(settles)
        #expect(world.arrival == .settled)
        #expect(world.activeBodyCount == 0)
        let fallen = try #require(world.body(for: Self.cup))
        #expect(abs(fallen.position.z - 10) <= DynamicBody.contactMargin)
        let lamp = try #require(world.body(for: Self.lamp))
        #expect(lamp.position == SIMD3(100, 0, 60))
        #expect(lamp.definition.inverseMass == 1 / lamp.definition.mass)
        #expect(world.drainSettledTransforms().map(\.key) == [Self.cup])

        let again = world.advanceArrival(isWorldWhole: true, in: Self.floor)
        #expect(!again)
        #expect(world.arrival == nil)
    }

    /// A body that skips the run carries the ones on top of it.
    @Test func aBodyLeansOnOneThatSkips() throws {
        var world = DynamicBodyWorld()
        try world.setCell(Self.cell, placements: [
            Self.placement(Self.cup, at: SIMD3(0, 0, 90)),
            Self.placement(Self.lamp, at: SIMD3(0, 0, 60), skips: true)
        ])
        world.settle(in: Self.floor)
        let cup = try #require(world.body(for: Self.cup))
        #expect(abs(cup.position.z - 80) <= DynamicBody.contactMargin)
        #expect(world.body(for: Self.lamp)?.position.z == 60)
    }

    @Test func aCorpseSettlesUnlessItSkips() {
        var world = RagdollWorld()
        world.add(RagdollFixture.pair(), for: Self.cup, in: Self.cell)
        world.add(RagdollFixture.pair(), for: Self.lamp, in: Self.cell)
        world.settle(in: RagdollFixture.floorWorld()) { $0 == Self.lamp }
        let areSettled = world.ragdolls.allSatisfy(\.instance.isSettled)
        #expect(areSettled)
        let heights = world.ragdolls.map { $0.instance.bodies[0].position.z }
        #expect(heights[0] < 30)
        #expect(heights[1] == 100)
    }
}
