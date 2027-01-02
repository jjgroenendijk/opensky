// A corpse keeps the place of each body while its cell is not loaded, and through a save.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct SavedRagdollTests {
    fileprivate static let corpse = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)

    @MainActor private struct Session {
        let world: FakeRagdollSessionWorld
        let store: WorldStateStore
        let coordinator: RagdollCoordinator
        let runtime: RagdollRuntime

        init() throws {
            world = FakeRagdollSessionWorld()
            store = WorldStateStore()
            world.ragdollResidents = [RagdollResident(
                key: SavedRagdollTests.corpse,
                position: .zero
            )]
            store.set(
                ActorDeathState(isDead: true), for: SavedRagdollTests.corpse,
                in: FakeRagdollSessionWorld.cell
            )
            coordinator = RagdollCoordinator(
                store: store, world: world,
                data: RagdollSessionData(loadDefinition: { _, _, _ in
                    RagdollFixture.limb().definition
                })
            )
            runtime = try #require(coordinator.runtime)
            step()
        }

        func step() {
            _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 0)
        }

        var bodies: [DynamicBody] {
            runtime.world.instance(for: SavedRagdollTests.corpse)?.bodies ?? []
        }

        func moveBodies(speed: SIMD3<Float>) {
            runtime.world.update(SavedRagdollTests.corpse) { instance in
                for index in instance.bodies.indices {
                    instance.bodies[index].position = SIMD3(Float(index) * 9, 50, 3)
                    instance.bodies[index].linearVelocity = speed
                }
            }
        }

        func reload() {
            let residents = world.ragdollResidents
            world.ragdollResidents = []
            world.residentRagdollCells = []
            step()
            world.ragdollResidents = residents
            world.residentRagdollCells = [FakeRagdollSessionWorld.cell]
            step()
        }
    }

    @Test func aCorpseComesBackInThePoseItWasUnloadedIn() throws {
        let session = try Session()
        session.moveBodies(speed: SIMD3(0, 0, 20))
        let before = session.bodies.map(\.position)
        session.reload()
        #expect(session.bodies.map(\.position) == before)
        #expect(session.bodies.allSatisfy { $0.linearVelocity == SIMD3(0, 0, 20) })
        #expect(session.store.component(SavedRagdoll.self, for: Self.corpse) == nil)
    }

    @Test func aStillCorpseRestsAtOnceAfterTheLoadOfASave() throws {
        let session = try Session()
        session.moveBodies(speed: .zero)
        let before = session.bodies.map(\.position)
        session.coordinator.storeRagdolls()
        session.coordinator.resetForLoad()
        #expect(session.bodies.isEmpty)
        session.step()
        #expect(session.bodies.map(\.position) == before)
        #expect(session.bodies.allSatisfy { $0.isSleeping })
    }

    @Test func aCorpseSavedInMidFallGoesOnFalling() throws {
        let session = try Session()
        session.moveBodies(speed: SIMD3(0, 0, -90))
        session.coordinator.storeRagdolls()
        session.coordinator.resetForLoad()
        session.step()
        #expect(session.bodies.allSatisfy { !$0.isSleeping && $0.linearVelocity.z == -90 })
    }

    @Test func aBodyFarFromItsActorIsNotPutBack() throws {
        let session = try Session()
        session.moveBodies(speed: .zero)
        var saved = try SavedRagdoll(#require(session.runtime.world.instance(for: Self.corpse)))
        saved.bodies[1].position = SIMD3(5000, 0, 0)
        session.runtime.restore(saved, of: Self.corpse, near: .zero, atRest: false)
        #expect(session.bodies[1].position.x == 9)
        saved.bodies.removeLast()
        saved.bodies[0].position = SIMD3(1, 1, 1)
        session.runtime.restore(saved, of: Self.corpse, near: .zero, atRest: false)
        #expect(session.bodies[0].position.x == 0, "another number of bodies puts nothing back")
    }
}
