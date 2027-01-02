// An actor its record places dead: it loads dead without death events, and a stored
// `XRGD` pose starts its ragdoll. Fake world, fixture limb.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RagdollPlacedDeathTests {
    private static let corpse = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)
    private static let pose = RagdollStoredPose(
        bones: [RagdollStoredBone(part: 0, position: SIMD3(0, 0, 7), rotation: .zero)],
        rootRotation: nil
    )

    private static func session(_ death: PlacedDeath?) -> (RagdollCoordinator, WorldStateStore) {
        let world = FakeRagdollSessionWorld()
        world.ragdollResidents = [RagdollResident(key: corpse, position: .zero)]
        world.placedDeaths[corpse] = death
        let store = WorldStateStore()
        let coordinator = RagdollCoordinator(
            store: store, world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
        return (coordinator, store)
    }

    private static func step(_ coordinator: RagdollCoordinator) -> [RagdollCommand] {
        coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)
    }

    @Test func anActorPlacedDeadLoadsDeadWithoutDeathEvents() throws {
        let (coordinator, _) = Self.session(PlacedDeath(startsDead: true, pose: nil))
        let commands = Self.step(coordinator)
        let runtime = try #require(coordinator.runtime)
        #expect(!commands.contains(.actorDied(Self.corpse)))
        #expect(coordinator.deathState(of: Self.corpse)?.isDead == true)
        #expect(runtime.deathEventsQueued == 0)
        #expect(runtime.world.isRagdolling(Self.corpse), "it falls from the pose it starts with")
    }

    @Test func aStoredPoseStartsTheRagdollOfADeadActor() throws {
        let (coordinator, _) = Self.session(PlacedDeath(startsDead: true, pose: Self.pose))
        _ = Self.step(coordinator)
        let runtime = try #require(coordinator.runtime)
        #expect(runtime.world.isRagdolling(Self.corpse))
        let body = try #require(runtime.world.ragdolls.first?.instance.bodies.first)
        #expect(body.position.z < 60, "the root body starts at the stored pose, not the clip's 120")
    }

    @Test func aLivingActorIgnoresTheStoredPose() throws {
        let (coordinator, _) = Self.session(PlacedDeath(startsDead: false, pose: Self.pose))
        _ = Self.step(coordinator)
        let runtime = try #require(coordinator.runtime)
        #expect(coordinator.deathState(of: Self.corpse) == nil)
        #expect(!runtime.world.isRagdolling(Self.corpse))
    }

    @Test func aCorpseThatCameToRestIgnoresTheRecordPose() throws {
        let (coordinator, store) = Self.session(PlacedDeath(startsDead: true, pose: Self.pose))
        var state = ActorDeathState(isDead: true)
        state.restingTransform = ReferenceTransformOverride(
            position: SIMD3(1, 2, 3), rotation: .zero
        )
        store.set(state, for: Self.corpse, in: FakeRagdollSessionWorld.cell)
        _ = Self.step(coordinator)
        let runtime = try #require(coordinator.runtime)
        let body = try #require(runtime.world.ragdolls.first?.instance.bodies.first)
        #expect(body.position.z > 60, "the record pose would put it near 7")
    }
}

/// The container menu on a dead actor plays its race's loot sounds; on a living one none.
@MainActor
struct RagdollLootSoundTests {
    @Test func onlyACorpsePlaysTheLootSounds() {
        let corpse = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)
        let living = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x102)
        let world = FakeRagdollSessionWorld()
        let store = WorldStateStore()
        store.set(ActorDeathState(isDead: true), for: corpse, in: FakeRagdollSessionWorld.cell)
        let coordinator = RagdollCoordinator(
            store: store, world: world,
            data: RagdollSessionData(loadDefinition: nil)
        )
        coordinator.containerMenu(on: corpse, closing: false)
        coordinator.containerMenu(on: living, closing: false)
        coordinator.containerMenu(on: corpse, closing: true)
        #expect(world.lootSounds == [
            .init(key: corpse, closing: false), .init(key: corpse, closing: true)
        ])
    }
}
