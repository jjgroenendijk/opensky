// A death that is held comes when the hold ends, and a dying timer goes on after a load.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import Testing

@MainActor
struct HeldDeathTests {
    private static let bandit = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)
    private let world = FakeRagdollSessionWorld()
    private let store = WorldStateStore()
    private let coordinator: RagdollCoordinator

    init() {
        world.ragdollResidents = [RagdollResident(key: Self.bandit, position: .zero)]
        world.held = [Self.bandit]
        coordinator = RagdollCoordinator(
            store: store, world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
    }

    private func step(_ delta: Float = 1 / 60) -> [RagdollCommand] {
        coordinator.advance(events: [], controls: RagdollGraphControls(), delta: delta)
    }

    @Test func aTriedDeathComesAtTheEndOfTheHoldByThePlayer() {
        coordinator.noteHit(
            CombatHitRecord(damage: 50, kind: .melee, attacker: Self.bandit), on: Self.bandit
        )
        world.zeroHealth = [Self.bandit]
        #expect(!step().contains(.actorDied(Self.bandit)))
        #expect(coordinator.deathState(of: Self.bandit) == nil)
        world.zeroHealth = []
        world.held = []
        #expect(step().contains(.actorDied(Self.bandit)), "healing does not remove the death")
        #expect(world.killers == [.player])
    }

    @Test func aScriptKillIsNotedOnlyWhileTheDeathIsHeld() {
        #expect(coordinator.tryHeldDeath(of: Self.bandit))
        world.held = []
        #expect(step().contains(.actorDied(Self.bandit)))
        #expect(!coordinator.tryHeldDeath(of: Self.bandit))
    }

    @Test func aHeldActorThatNobodyKillsLives() {
        #expect(step().isEmpty)
        world.held = []
        #expect(!step().contains(.actorDied(Self.bandit)))
    }

    @Test func thePlayerDiesWhenTheHoldEnds() {
        world.held = [.player]
        #expect(coordinator.tryHeldDeath(of: .player))
        let held = PlayerHealthSample(points: 50, atZero: .held)
        #expect(coordinator.advancePlayerDeath(by: 0.1, health: held).isEmpty)
        let free = PlayerHealthSample(points: 50, atZero: .dies)
        #expect(coordinator.advancePlayerDeath(by: 0.1, health: free) == [.die])
    }

    @Test func aSavedDyingTimerGoesOnAfterTheLoad() throws {
        world.held = []
        world.zeroHealth = [Self.bandit]
        _ = step()
        _ = step(0.5)
        coordinator.storeDyingTimes()
        let saved = try #require(store.component(SavedDyingTime.self, for: Self.bandit))
        #expect(saved.secondsLeft < 1.6)
        #expect(saved.secondsLeft > 1.4)
        coordinator.resetForLoad()
        #expect(store.component(SavedDyingTime.self, for: Self.bandit) == nil)
        #expect(coordinator.runtime?.dying[Self.bandit]?.secondsLeft == saved.secondsLeft)
        _ = step(1.6)
        #expect(world.finishedDeaths == [Self.bandit])
    }
}
