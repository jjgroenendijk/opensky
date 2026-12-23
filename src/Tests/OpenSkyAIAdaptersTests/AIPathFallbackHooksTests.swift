// What the fallback of a failed path asks the session
// (docs/skyrim/ai/failed-paths.md#the-fallback).

@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct AIPathFallbackHooksTests {
    private let host = AIHost()
    private let hooks: NPCPathFallbackHooks
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
        hooks = AIPathFallbackHooks.hooks(game: host, renderer: { nil })
    }

    /// The states of a save come once after each load.
    @Test func eachLoadHandsOnItsStatesOnce() {
        let state = PathFailureState(count: 2, place: .zero, space: nil)
        host.fakeWorldState.sortedDirtyKeysResult = [Self.actor]
        host.fakeWorldState.componentResult = state
        #expect(hooks.takeLoaded() == [Self.actor: state])
        #expect(hooks.takeLoaded() == nil)
        host.fakeWorldState.componentResult = nil
        host.fakeWorldState.restoreCount += 1
        #expect(hooks.takeLoaded()?.isEmpty == true)
        #expect(hooks.takeLoaded() == nil)
    }

    @Test func aFallenActorHoldsStill() {
        #expect(!hooks.holdsStill(Self.actor))
        let ragdoll = host.fakeRagdoll
        let knockdowns = FakeKnockdownTrackerPort()
        knockdowns.isKnockedDownResult = true
        ragdoll.knockdowns = knockdowns
        #expect(hooks.holdsStill(Self.actor))
    }

    @Test func aSeatedActorLeavesItsSeatWithNoExitClip() throws {
        hooks.leaveSeat(Self.actor)
        #expect(host.fakeFurniture.vacateCalls.isEmpty)
        let seat = PackageSeat(
            furniture: .generated(9), index: 0,
            seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
        )
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(seat: seat, entry: 1)
        hooks.leaveSeat(Self.actor)
        #expect(host.fakeFurniture.vacateCalls == [Self.actor])
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        #expect(idles.leaveFurnitureCalls.map(\.exit) == [.instant])
    }

    /// The loading screen, the talk with the player, and a session without a picture.
    @Test func theHooksReadTheSession() {
        #expect(!hooks.isLoading())
        host.fakeLoadingScreens.isCovering = true
        #expect(hooks.isLoading())
        #expect(hooks.talker() == nil)
        #expect(hooks.isDrawn(Self.actor))
        #expect(hooks.camera() == nil)
        hooks.setFailures(Self.actor, PathFailureState(count: 1, place: .zero, space: nil), nil)
        hooks.setFailures(Self.actor, nil, nil)
        #expect(host.fakeWorldState.setCalls.count == 1)
        #expect(host.fakeWorldState.resetKindForCalls.map(\.kind) == [.pathFailures])
    }
}
