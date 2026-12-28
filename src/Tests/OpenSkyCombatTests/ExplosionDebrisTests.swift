// Debris from a destruction stage: the copies each piece makes, physics pieces that fall and
// fade, and particle pieces that stay.

import Foundation
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ExplosionDebrisTests {
    private static let spawn = DebrisSpawn(total: 6, center: .zero, scale: 1)

    private static func runtime(physics: DebrisPhysics? = nil) throws -> ExplosionRuntime {
        let runtime = try ExplosionRuntime(
            records: ExplosionRuntimeTests.records(), itemPlugin: ExplosionRuntimeTests.plugin
        )
        runtime.debrisPhysics = physics
        return runtime
    }

    private static func throwPieces(_ runtime: ExplosionRuntime, scale: Float) -> Int {
        runtime.throwDebris(
            ExplosionRuntimeTests.key(0x911), at: SIMD3(0, 0, 300), scale: scale, count: 6
        )
    }

    /// A box of 0.3 Havok units, with the motion and the mass given.
    private static func rock(motionSystem: UInt8, mass: Float) -> Data {
        var dynamics = NIFCollisionFixture.Dynamics()
        dynamics.mass = mass
        dynamics.friction = 0.6
        dynamics.maxLinearVelocity = 100
        dynamics.maxAngularVelocity = 30
        return NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(collisionRef: 1))),
            .init("bhkCollisionObject", NIFCollisionFixture.collisionObject(body: 2)),
            .init("bhkRigidBody", NIFCollisionFixture.rigidBody(
                shape: 3, motionSystem: motionSystem, dynamics: dynamics
            )),
            .init("bhkBoxShape", NIFCollisionFixture.box(SIMD3(repeating: 0.3)))
        ])
    }

    private static func physics(
        motionSystem: UInt8, mass: Float, bodies: FakeDebrisBodies
    ) -> DebrisPhysics {
        let files = InMemoryFileSource(files: [
            "meshes\\rock01.nif": rock(motionSystem: motionSystem, mass: mass)
        ])
        return DebrisPhysics(
            collisionModels: NIFCollisionLibrary(fileSystem: files), bodies: bodies
        )
    }

    /// A physics piece fades over its last second and goes at 90 s; a particle piece stays
    /// put, is ten times bigger, and goes at 10 s.
    @Test func debrisPiecesFollowTheirCollisionFlag() throws {
        let runtime = try Self.runtime()
        #expect(Self.throwPieces(runtime, scale: 2) == 5)
        let physics = runtime.debris.filter(\.isPhysics)
        let particles = runtime.debris.filter { !$0.isPhysics }
        #expect(physics.count == 4 && physics.allSatisfy { $0.scale == 2 })
        #expect(particles.count == 1 && particles.allSatisfy { $0.scale == 20 })
        runtime.advance(10.5)
        #expect(runtime.debris.count == 4)
        runtime.advance(79)
        #expect(runtime.debris.allSatisfy { abs($0.opacity - 0.5) < 1e-3 })
        #expect(runtime.debris.allSatisfy { $0.position == SIMD3(0, 0, 300) })
        runtime.advance(1)
        #expect(runtime.debris.isEmpty)
    }

    @Test func aPieceWithAMovableBodyFallsTumblesAndComesToRest() throws {
        let bodies = FakeDebrisBodies()
        let runtime = try Self.runtime(
            physics: Self.physics(motionSystem: 3, mass: 8, bodies: bodies)
        )
        #expect(Self.throwPieces(runtime, scale: 1) == 5)
        let start = runtime.debris
        #expect(start.map { $0.bodyKey != nil } == start.map(\.isPhysics))
        #expect(bodies.world.bodyCount == 4)
        #expect(bodies.world.bodies.allSatisfy {
            $0.linearVelocity == .zero && $0.angularVelocity == .zero
        })
        for _ in 0 ..< 1800 {
            bodies.step(1 / 100)
            runtime.advance(1 / 100)
        }
        for (first, last) in zip(start, runtime.debris) {
            guard last.isPhysics else {
                #expect(last.position == first.position)
                continue
            }
            let body = last.bodyKey.flatMap { bodies.world.body(for: $0) }
            #expect(body?.isSleeping == true)
            #expect(
                last.position.z > 50 && last.position.z < 200,
                "it lies on the floor or a piece"
            )
            #expect(abs(simd_dot(last.rotation, first.rotation)) < 0.999, "it turned over")
        }
    }

    /// A cell that unloads takes the body, and the piece stays where it was last seen.
    @Test func aBodyGoesWithItsExpiredPieceAndAPieceOutlivesItsBody() throws {
        let bodies = FakeDebrisBodies()
        let runtime = try Self.runtime(
            physics: Self.physics(motionSystem: 3, mass: 8, bodies: bodies)
        )
        _ = Self.throwPieces(runtime, scale: 1)
        bodies.step(0.5)
        runtime.advance(0.5)
        let lost = try #require(runtime.debris.first { $0.bodyKey != nil })
        #expect(lost.position != SIMD3(0, 0, 300), "the piece follows its body")
        try bodies.removeDebris(#require(lost.bodyKey))
        bodies.step(0.5)
        runtime.advance(0.5)
        #expect(runtime.debris.contains { $0.position == lost.position })
        #expect(bodies.world.bodyCount == 3)
        runtime.advance(89.5)
        #expect(runtime.debris.isEmpty)
        #expect(bodies.world.bodyCount == 0)
    }

    /// Some of the game's debris models have a fixed body without mass: they hang in the air.
    @Test func aPieceWithAFixedBodyStaysWhereItIs() throws {
        let bodies = FakeDebrisBodies()
        let runtime = try Self.runtime(
            physics: Self.physics(motionSystem: 5, mass: 0, bodies: bodies)
        )
        #expect(Self.throwPieces(runtime, scale: 1) == 5)
        runtime.advance(0.1)
        #expect(runtime.debris.allSatisfy {
            $0.bodyKey == nil && $0.position == SIMD3(0, 0, 300)
        })
    }

    /// The copies per piece: percentage × total ÷ 100 rounded down, or one copy while the
    /// running sum is below the total.
    @Test(arguments: [
        ([10, 10, 10], 6, [1, 1, 1]),
        ([10, 10, 10], 2, [1, 1]),
        ([100, 10], 6, [6]),
        ([0, 50], 4, [2])
    ])
    func debrisCopiesFollowTheCountRule(percentages: [UInt8], total: Int, copies: [Int]) {
        let models = percentages.enumerated().map {
            Debris.Model(percentage: $1, path: "piece\($0).nif", hasCollision: false)
        }
        #expect(DebrisSelection.counts(models, total: total).map(\.copies) == copies)
    }

    @Test func debrisFacingIsSeeded() throws {
        let models = try ExplosionRuntimeTests.records().debris.records.first?.record.models ?? []
        let first = DebrisSelection.spawn(models, Self.spawn, seed: 7)
        let second = DebrisSelection.spawn(models, Self.spawn, seed: 7)
        #expect(first.map(\.rotation.vector) == second.map(\.rotation.vector))
        #expect(Set(first.map(\.rotation.vector)).count == first.count)
    }
}

/// The bodies of a cell with a floor at height 50.
@MainActor
private final class FakeDebrisBodies: DebrisBodies {
    var world = DynamicBodyWorld()

    func step(_ seconds: Float) {
        world.advance(by: seconds, world: DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor(z: 50)])
        ))
    }

    func addDebris(
        _ definition: DynamicBodyDefinition,
        at pose: (position: SIMD3<Float>, orientation: simd_quatf)
    ) -> ReferenceKey? {
        world.addDebris(definition, at: pose, in: .interior(FormID(0x10)))
    }

    func debrisBody(_ key: ReferenceKey) -> DynamicBody? {
        world.body(for: key)
    }

    func removeDebris(_ key: ReferenceKey) {
        world.remove(key)
    }
}
