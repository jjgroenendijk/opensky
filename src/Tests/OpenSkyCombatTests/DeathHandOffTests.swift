// The death of an NPC with a graph: the death action picks the event, the actor's own graph
// hands off, and an actor whose graph does not get there falls at once.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct DeathHandOffTests {
    private static let bandit = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)
    private static let other = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x102)

    @MainActor
    private struct Session {
        let coordinator: RagdollCoordinator
        let world: FakeRagdollSessionWorld
        let runtime: RagdollRuntime

        func step() {
            _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)
        }

        func falls(_ key: ReferenceKey) -> Bool {
            runtime.world.isRagdolling(key)
        }
    }

    private static func session(taking events: Set<String>) throws -> Session {
        let world = FakeRagdollSessionWorld()
        world.ragdollResidents = [bandit, other].map {
            RagdollResident(key: $0, position: .zero)
        }
        world.zeroHealth = [bandit, other]
        world.declaredActorEvents = events
        let coordinator = RagdollCoordinator(
            store: WorldStateStore(), world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
        return try Session(
            coordinator: coordinator, world: world, runtime: #require(coordinator.runtime)
        )
    }

    @Test func eachActorFallsWithItsOwnGraph() throws {
        let session = try Self.session(taking: [RagdollGraphNames.deathAnim])
        session.step()
        #expect(session.world.actions == Array(repeating: RagdollGraphNames.deathAction, count: 2))
        #expect(session.runtime.pendingHandOffs == [Self.bandit, Self.other])
        session.coordinator.hearGraphEvent(RagdollGraphNames.addRagdollToWorld, from: Self.bandit)
        session.step()
        #expect(!session.falls(Self.bandit), "the bodies still follow the clip")
        session.coordinator.hearGraphEvent(
            RagdollGraphNames.removeCharacterController, from: Self.bandit
        )
        session.step()
        #expect(session.falls(Self.bandit))
        #expect(!session.falls(Self.other))
    }

    @Test func aGraphThatNeverHandsOffStillEndsInARagdoll() throws {
        let session = try Self.session(taking: [RagdollGraphNames.deathAnim])
        session.step()
        session.world.carriesFalls = false
        session.step()
        #expect(session.falls(Self.bandit) && session.falls(Self.other))
    }

    @Test func anActorWithoutADeathIdleFallsAtOnce() throws {
        let session = try Self.session(taking: [RagdollGraphNames.deathAnim])
        session.world.deathEvent = nil
        session.step()
        #expect(session.falls(Self.bandit))
    }

    @Test func anInstantDeathUsesItsOwnAction() throws {
        let session = try Self.session(taking: [])
        session.runtime.noteZeroHealth(of: Self.bandit, killer: nil, manner: .straightToRagdoll)
        #expect(session.world.actions == [RagdollGraphNames.instantDeathAction])
        #expect(session.falls(Self.bandit))
    }

    @Test func theBlendComesFromTheActorsOwnGraph() throws {
        let session = try Self.session(taking: [])
        session.world.actorControls = RagdollGraphControls(blendDuration: 0.25)
        session.step()
        #expect(session.runtime.world.instance(for: Self.bandit)?.blendDuration == 0.25)
    }
}
