// A paralysed living actor: its ragdoll falls, it lies as long as the paralysis runs, and
// then it gets up at once.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct ParalysisFallTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)

    private let world = FakeRagdollSessionWorld()
    private let coordinator: RagdollCoordinator

    init() {
        world.ragdollResidents = [RagdollResident(key: Self.actor, position: .zero)]
        coordinator = RagdollCoordinator(
            store: WorldStateStore(), world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
    }

    private func step(_ delta: Float = 1 / 60) -> [RagdollCommand] {
        coordinator.advance(events: [], controls: RagdollGraphControls(), delta: delta)
    }

    private func getsUp(_ commands: [RagdollCommand]) -> Bool {
        commands.contains {
            if case .getUp(Self.actor, _, _) = $0 {
                return true
            }
            return false
        }
    }

    @Test func aParalysedActorFallsWithNoPush() throws {
        world.paralysed = [Self.actor]
        let commands = step()
        #expect(commands.contains(.enterKnockdown(Self.actor)))
        let instance = try #require(coordinator.runtime?.world.instance(for: Self.actor))
        #expect(instance.bodies.allSatisfy { $0.linearVelocity == .zero })
        #expect(coordinator.deathState(of: Self.actor) == nil)
    }

    /// The rider of a mount that died falls the same way, but gets up like after any knockdown.
    @Test func aCollapsedActorFallsWithNoPushAndGetsUp() throws {
        #expect(coordinator.collapse(Self.actor, downTime: 15))
        #expect(!coordinator.collapse(Self.actor, downTime: 15), "it lies already")
        #expect(step().contains(.enterKnockdown(Self.actor)))
        let instance = try #require(coordinator.runtime?.world.instance(for: Self.actor))
        #expect(instance.bodies.allSatisfy { abs($0.linearVelocity.x) < 1 })
        #expect(getsUp(step(20)))
    }

    @Test func itLiesUntilTheParalysisEndsThenGetsUpAtOnce() {
        world.paralysed = [Self.actor]
        _ = step()
        let later = step(20)
        #expect(!getsUp(later), "the 15 s of a knockdown do not raise it")
        #expect(!later.contains(.enterKnockdown(Self.actor)), "it falls once")
        world.paralysed = []
        #expect(getsUp(step()))
    }

    @Test func anActorThatIsGettingUpFallsAgain() {
        world.paralysed = [Self.actor]
        _ = step()
        world.paralysed = []
        #expect(getsUp(step()))
        world.paralysed = [Self.actor]
        let again = step()
        #expect(again.contains(.enterKnockdown(Self.actor)))
        #expect(coordinator.knockdowns.phases[Self.actor] == .down(remaining: 0))
    }

    @Test func aGrabbedActorHangsAndAGrabbedBodyStaysDown() {
        world.paralysed = [Self.actor]
        world.grabbed = [Self.actor]
        _ = step()
        #expect(!coordinator.knockdowns.isKnockedDown(Self.actor))
        world.grabbed = []
        _ = step()
        world.paralysed = []
        world.grabbed = [Self.actor]
        #expect(!getsUp(step()))
        world.grabbed = []
        #expect(getsUp(step()))
    }

    @Test func aParalysedActorThatDiesStaysACorpse() {
        world.paralysed = [Self.actor]
        _ = step()
        world.zeroHealth = [Self.actor]
        _ = step()
        world.paralysed = []
        #expect(!getsUp(step(20)))
        #expect(!coordinator.knockdowns.isKnockedDown(Self.actor))
    }
}
