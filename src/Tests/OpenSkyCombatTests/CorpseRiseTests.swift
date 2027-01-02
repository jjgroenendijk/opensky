// A corpse that a Reanimate effect raises stays dead until its get-up clip ends
// (docs/skyrim/magic/raising-a-corpse.md).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CorpseRiseTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)

    private final class Risen {
        var times = 0
    }

    private let world = FakeRagdollSessionWorld()
    private let coordinator: RagdollCoordinator
    private let risen = Risen()

    init() {
        world.ragdollResidents = [RagdollResident(key: Self.actor, position: .zero)]
        coordinator = RagdollCoordinator(
            store: WorldStateStore(), world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
    }

    private func advance(_ delta: Float = 1 / 60) -> [RagdollCommand] {
        coordinator.advance(events: [], controls: RagdollGraphControls(), delta: delta)
    }

    /// Kills the actor and starts its rise.
    private func raise() -> Bool {
        world.zeroHealth = [Self.actor]
        _ = advance()
        world.zeroHealth = []
        let risen = risen
        return coordinator.raiseCorpse(Self.actor) { risen.times += 1 }
    }

    @Test func theClipsEndLetsTheCorpseLive() throws {
        world.riseStarts = [.waiting, .playing]
        #expect(raise())
        #expect(coordinator.isRising(Self.actor))
        _ = advance()
        _ = advance()
        #expect(world.riseQuestions == [Self.actor, Self.actor])
        #expect(coordinator.deathState(of: Self.actor)?.isDead == true)
        #expect(coordinator.knockdowns.isKnockedDown(Self.actor), "the pose fades to the clip")
        #expect(advance(2).contains(.endKnockdown(Self.actor)))
        #expect(try !#require(coordinator.runtime).world.isRagdolling(Self.actor))
        #expect(risen.times == 0)
        coordinator.finishRise(of: Self.actor)
        coordinator.finishRise(of: Self.actor)
        #expect(risen.times == 1)
        #expect(!coordinator.isRising(Self.actor))
        #expect(world.riseQuestions.count == 2, "a playing clip is not asked again")
    }

    @Test func aClipWithoutItsMarkEndsAfterItsLength() {
        world.riseStarts = [.playing]
        #expect(raise())
        _ = advance()
        _ = advance(3)
        #expect(risen.times == 0)
        _ = advance(3)
        #expect(risen.times == 1)
    }

    @Test func aCorpseWithNoGraphLivesAtOnce() {
        #expect(raise())
        _ = advance()
        #expect(risen.times == 1)
    }

    @Test func aCorpseThatUnloadsLivesAtOnce() {
        world.riseStarts = [.waiting]
        #expect(raise())
        world.ragdollResidents = []
        _ = advance()
        #expect(risen.times == 1)
    }

    /// The effect ended first: the corpse falls again and never lives.
    @Test func aCancelledRiseLeavesACorpse() throws {
        world.riseStarts = [.playing]
        #expect(raise())
        _ = advance()
        coordinator.cancelRise(of: Self.actor)
        coordinator.cancelRise(of: Self.actor)
        #expect(advance().filter { $0 == .endKnockdown(Self.actor) }.count == 1)
        #expect(try #require(coordinator.runtime).world.isRagdolling(Self.actor))
        _ = advance(10)
        #expect(risen.times == 0)
        #expect(coordinator.deathState(of: Self.actor)?.isDead == true)
    }

    /// A load brings another world: the clip that ran before it lets nobody live there.
    @Test func aLoadEndsARiseWithoutLife() {
        world.riseStarts = [.playing]
        #expect(raise())
        _ = advance()
        coordinator.resetForLoad()
        #expect(!coordinator.isRising(Self.actor))
        #expect(!coordinator.knockdowns.isKnockedDown(Self.actor))
        _ = advance(10)
        #expect(risen.times == 0)
    }

    @Test func onlyALoadedCorpseRises() {
        #expect(!coordinator.raiseCorpse(Self.actor) {})
        #expect(raise())
        #expect(!coordinator.raiseCorpse(Self.actor) {}, "it rises already")
    }

    /// The load puts the clip back at its saved time, and the body is no ragdoll.
    @Test func aLoadedRiseGoesOnFromItsSavedTime() throws {
        world.riseStarts = [.playing]
        #expect(raise())
        _ = advance()
        _ = advance(2)
        coordinator.storeCorpseRises()
        #expect(coordinator.store.component(SavedCorpseRise.self, for: Self.actor)?.elapsed == 2)
        coordinator.resetForLoad()
        _ = advance()
        #expect(try !#require(coordinator.runtime).world.isRagdolling(Self.actor))
        let risen = risen
        #expect(coordinator.raiseCorpse(Self.actor) { risen.times += 1 })
        #expect(coordinator.store.component(SavedCorpseRise.self, for: Self.actor) == nil)
        #expect(world.riseQuestions.count == 1, "the clip does not start again")
        _ = advance(3)
        #expect(risen.times == 0)
        _ = advance(1)
        #expect(risen.times == 1)
    }

    /// The effect of a loaded save is gone, so the corpse falls.
    @Test func aSavedRiseWithoutItsEffectFalls() throws {
        world.riseStarts = [.playing]
        #expect(raise())
        _ = advance()
        coordinator.storeCorpseRises()
        coordinator.resetForLoad()
        coordinator.cancelRise(of: Self.actor)
        _ = advance()
        #expect(try #require(coordinator.runtime).world.isRagdolling(Self.actor))
    }
}
