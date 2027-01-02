// Objects with joints among the loose bodies: a hanging sign swings, rests, and breaks.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct JointedPropTests {
    private static let key = ReferenceKey.generated(7)
    private static let cell = CellSceneLocation.interior(FormID(0x10))
    private static let origin = SIMD3<Float>(100, 0, 500)

    private static func definition(
        _ model: NIFCollisionModel, scale: Float = 1
    ) -> JointedPropDefinition? {
        JointedPropDefinition(model: model, referenceScale: scale) { $0.dynamics.isSimulated }
    }

    private static func placements(
        _ model: NIFCollisionModel, scale: Float = 1
    ) throws -> [DynamicBodyPlacement] {
        let prop = try #require(definition(model, scale: scale))
        return prop.parts.map { part, body in
            var placement = DynamicBodyPlacement(
                key: key, reference: FormID(0x70), definition: body, originPosition: origin,
                orientation: .identityRotation
            )
            placement.part = part
            placement.joints = part.index == 0 ? prop.joints : []
            return placement
        }
    }

    private static func world(
        _ model: NIFCollisionModel, scale: Float = 1
    ) throws -> DynamicBodyWorld {
        var world = DynamicBodyWorld()
        try world.setCell(cell, placements: placements(model, scale: scale), sequence: 1)
        return world
    }

    private static func run(_ world: inout DynamicBodyWorld, seconds: Float) {
        for _ in 0 ..< Int(seconds * 60) {
            world.advance(by: 1.0 / 60, world: DynamicStepWorld())
        }
    }

    private static func board(_ world: DynamicBodyWorld) throws -> DynamicBody {
        try #require(world.bodies.first { $0.part?.node == "board" })
    }

    @Test func theFixedEndOfAJointIsAnAnchor() throws {
        let prop = try #require(Self.definition(JointedPropFixture.sign()))
        #expect(prop.parts.map(\.part.node) == ["board", "sign"])
        #expect(prop.parts.map(\.part.isAnchor) == [false, true])
        #expect(prop.joints.count == 1)
        #expect(prop.joints[0].breakImpulse == nil)
    }

    @Test func aMovingRootComesFirst() throws {
        let prop = try #require(Self.definition(JointedPropFixture.sign(bracketMoves: true)))
        #expect(prop.parts.map(\.part.node) == ["sign", "board"])
        #expect(prop.parts.map(\.part.movesReference) == [true, false])
    }

    @Test func aHangingSignSwingsAndComesToRestUnderItsHinge() throws {
        var world = try Self.world(JointedPropFixture.sign())
        Self.run(&world, seconds: 1)
        let hanging = Self.origin - SIMD3(0, 0, JointedPropFixture.drop)
        #expect(try simd_distance(Self.board(world).position, hanging) < 1)
        world.applyImpulse(SIMD3(0, 1500, 0), at: hanging, to: Self.key)
        Self.run(&world, seconds: 0.2)
        let pushed = try Self.board(world).position
        #expect(pushed.y > 5)
        #expect(abs(simd_distance(pushed, Self.origin) - JointedPropFixture.drop) < 1)
        let moves = try #require(world.partMoves(of: FormID(0x70)))
        #expect(Set(moves.keys) == ["board"])
        #expect(world.instanceDeltas.isEmpty)
        #expect(world.bodyCount == 1)
        #expect(world.referenceBodies.count == 1)
    }

    @Test func theMoveOfAPartIsInTheScaleOfTheModel() throws {
        var world = try Self.world(JointedPropFixture.sign(), scale: 2)
        let middle = Self.origin - SIMD3(0, 0, 2 * JointedPropFixture.drop)
        #expect(try simd_distance(Self.board(world).position, middle) < 0.01)
        world.applyImpulse(SIMD3(0, 4000, 0), at: middle, to: Self.key)
        Self.run(&world, seconds: 0.2)
        let move = try #require(world.partMoves(of: FormID(0x70))?["board"])
        let drawn = move * SIMD4(0, 0, -JointedPropFixture.drop, 1)
        let live = try (Self.board(world).position - Self.origin) / 2
        #expect(simd_distance(SIMD3(drawn.x, drawn.y, drawn.z), live) < 0.01)
    }

    @Test func aWeakJointBreaksAndTheBoardFalls() throws {
        // One solve holds 10 kg x 9.81 / 60 = 1.6 Havok units.
        var weak = try Self.world(JointedPropFixture.sign(breakable: 1))
        var strong = try Self.world(JointedPropFixture.sign(breakable: 20))
        Self.run(&weak, seconds: 1)
        Self.run(&strong, seconds: 1)
        #expect(try Self.board(weak).position.z < 300)
        #expect(try Self.board(strong).position.z > 460)
        #expect(weak.props[Self.key]?.isEmpty == true)
    }

    @Test func aHardPushBreaksAStrongJoint() throws {
        var world = try Self.world(JointedPropFixture.sign(breakable: 20))
        let hanging = Self.origin - SIMD3(0, 0, JointedPropFixture.drop)
        world.applyImpulse(SIMD3(0, 0, -40 * 70), at: hanging, to: Self.key)
        Self.run(&world, seconds: 1)
        #expect(try Self.board(world).position.z < 300)
    }

    @Test func aRebuildKeepsTheSwingAndTheBrokenJoint() throws {
        let model = JointedPropFixture.sign(breakable: 1)
        var world = try Self.world(model)
        Self.run(&world, seconds: 0.5)
        let before = try Self.board(world).position
        try world.setCell(Self.cell, placements: Self.placements(model), sequence: 2)
        #expect(try Self.board(world).position == before)
        #expect(world.props[Self.key]?.isEmpty == true)
        world.removeCell(Self.cell)
        #expect(world.bodies.isEmpty)
        #expect(world.props.isEmpty)
    }

    /// The first swing after the load is no change. A push on the sign at rest is one.
    @Test func aPushedSignKeepsThePoseOfItsBoard() throws {
        var world = try Self.world(JointedPropFixture.sign())
        Self.run(&world, seconds: 20)
        #expect(try Self.board(world).isSleeping)
        #expect(world.savedBodies(of: Self.key) == nil)
        let hanging = Self.origin - SIMD3(0, 0, JointedPropFixture.drop)
        world.applyImpulse(SIMD3(0, 1500, 0), at: hanging, to: Self.key)
        Self.run(&world, seconds: 0.2)
        let saved = try #require(world.savedBodies(of: Self.key))
        #expect(saved.count == 1)
        #expect(saved.first?.speeds != nil)

        var loaded = try Self.world(JointedPropFixture.sign())
        loaded.restore(saved, of: Self.key)
        #expect(try Self.board(loaded).position == Self.board(world).position)
        #expect(try Self.board(loaded).linearVelocity == Self.board(world).linearVelocity)
        #expect(loaded.savedBodies(of: Self.key) == saved)
        loaded.remove(Self.key)
        #expect(loaded.savedBodies(of: Self.key) == nil)
    }

    @Test func aPartFarAwayOrOfAnotherModelIsNotPlaced() throws {
        let model = JointedPropFixture.sign()
        var world = try Self.world(model)
        let before = try Self.board(world).position
        let far = SavedBody(
            position: Self.origin + SIMD3(5000, 0, 0), rotation: SIMD4(0, 0, 0, 1), speeds: nil
        )
        world.restore([far, far], of: Self.key)
        #expect(world.movedObjects.isEmpty)
        world.restore([far], of: Self.key)
        #expect(try Self.board(world).position == before)
        #expect(try Self.board(world).isSleeping)
    }

    @Test func aBodyOnTheRootStandsWhereItsReferenceDoes() throws {
        var world = try Self.world(JointedPropFixture.sign(bracketMoves: true))
        let away = SavedBody(
            position: Self.origin + SIMD3(50, 0, 0), rotation: SIMD4(0, 0, 0, 1), speeds: nil
        )
        world.restore([away, away], of: Self.key)
        #expect(world.bodies.first?.position == Self.origin)
        #expect(try Self.board(world).position == away.position)
    }

    @Test func anObjectThatHangsOnNothingIsSavedWhereItsRootRests() throws {
        var world = try Self.world(JointedPropFixture.sign(bracketMoves: true))
        let floor = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor(extent: 2000)])
        )
        for _ in 0 ..< 1200 {
            world.advance(by: 1.0 / 60, world: floor)
        }
        let settled = world.drainSettledTransforms()
        #expect(settled.count == 1)
        #expect(settled.first.map { $0.placement.position.z < 100 } == true)
        #expect(world.instanceDeltas[0x70] != nil)
    }
}
