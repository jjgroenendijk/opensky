// What takes a seated or a rising actor off its furniture at once.
// See docs/skyrim/ai/ai-process-levels.md.

import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AISeatLossTests {
    enum Loss: CaseIterable, Sendable {
        case unloaded, killed, knockedDown, disabled, moved, furnitureGone
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let seat = PackageSeat(
        furniture: .plugin(name: "base.esm", objectID: 0x30), index: 0,
        seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
    )

    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let idles: FakeIdlePort
    private let knockdowns = FakeKnockdownTrackerPort()

    /// Everything the seat needs is there: a live actor at the root, and its chair.
    init() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        adapter = AIWorldAdapter(game: host, stage: nil)
        idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        host.fakeRagdoll.knockdowns = knockdowns
        host.fakeStreamer.referenceEntryKeyResult = try FakeRuntimeStateWorld
            .referenceEntry(objectID: 0x30)
        host.fakeStreamer.residents.residentInteractionResult = Self.chair
        host.fakeActorWorld.combatActorResult = Self.observation(at: .zero)
    }

    @Test func onlyAStandingActorDoesNotLie() {
        for (state, lies) in [(KnockedState.lying, true), (.rising, true), (.standing, false)] {
            knockdowns.knockedStateResult = state
            #expect(adapter.worlds.packageActorLies(Self.actor) == lies)
        }
    }

    private static var chair: PlacedInteraction {
        var chair = PlacedInteraction(
            reference: FormID(0x30), base: FormID(0x700), position: .zero, name: "Chair",
            action: .activate, actionLabel: "Sit", sounds: nil
        )
        chair.seats = [seat.seat]
        return chair
    }

    private static func observation(
        at feet: SIMD3<Float>, isDead: Bool = false
    ) -> CombatActorObservation {
        CombatActorObservation(key: actor, feet: feet, isDead: isDead)
    }

    private func apply(_ loss: Loss) {
        switch loss {
        case .unloaded: host.fakeActorWorld.combatActorResult = nil
        case .killed:
            host.fakeActorWorld.combatActorResult = Self.observation(at: .zero, isDead: true)
        case .knockedDown: knockdowns.isKnockedDownResult = true
        case .disabled: host.fakeWorldState.componentResult = ReferenceEnableState.disabled
        case .moved:
            host.fakeActorWorld.combatActorResult = Self.observation(at: SIMD3(1000, 0, 0))
        case .furnitureGone: host.fakeStreamer.residents.residentInteractionResult = nil
        }
    }

    @Test(arguments: Loss.allCases)
    func aSeatedActorLeavesInstantly(loss: Loss) {
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        adapter.seating.poses.releaseMovedActors()
        #expect(host.fakeFurniture.vacateCalls.isEmpty)
        apply(loss)
        adapter.seating.poses.releaseMovedActors()
        #expect(host.fakeFurniture.vacateCalls == [Self.actor])
        #expect(idles.leaveFurnitureCalls.map(\.exit) == (loss == .killed ? [] : [.instant]))
        #expect(idles.forgetFurnitureCalls == [Self.actor])
    }

    /// The package of a dead actor ends, and its seat with it, without a getting-up clip.
    @Test func aDeadActorDoesNotGetUp() {
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        apply(.killed)
        adapter.seating.unseatPackageActor(Self.actor, from: Self.seat)
        #expect(host.fakeFurniture.vacateCalls == [Self.actor])
        #expect(idles.leaveFurnitureCalls.isEmpty)
    }

    @Test func aRisingActorThatUnloadsStopsRising() {
        host.fakeFurniture.exits[Self.actor] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        adapter.seating.poses.releaseMovedActors()
        #expect(idles.forgetFurnitureCalls.isEmpty)
        apply(.unloaded)
        adapter.seating.poses.releaseMovedActors()
        #expect(idles.forgetFurnitureCalls == [Self.actor])
    }

    /// An idle over the seat may carry the root away.
    @Test func aDisplacedActorKeepsItsSeat() {
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        host.fakeFurniture.isDisplacedResult = true
        apply(.moved)
        adapter.seating.poses.releaseMovedActors()
        #expect(host.fakeFurniture.vacateCalls.isEmpty)
    }

    @Test func aKilledPlayerLeavesTheSeatWithNoExitIdle() {
        host.gameSession = FakeGameSessionPort()
        host.fakeFurniture.occupancies[.player] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        host.fakeWorldState.deltaResult = ReferenceStateDelta(
            components: [.death: ActorDeathState(isDead: true).erased]
        )
        adapter.seating.poses.releaseMovedPlayer()
        #expect(host.fakeFurniture.vacateCalls == [.player])
        #expect(idles.leaveFurnitureCalls.isEmpty)
        #expect(idles.forgetFurnitureCalls == [.player])
    }

    @Test(arguments: [
        (FurnitureUse.SitState.loading, FurnitureUse.SitState?.some(.readyToSit)),
        (.readyToSit, .readyToSit), (.sitting, nil), (.readyToStand, .readyToStand)
    ])
    func onlyAnActorOnItsWayChangesItsSeat(
        state: FurnitureUse.SitState, change: FurnitureUse.SitState?
    ) {
        idles.furnitureResolution = FurnitureConditionResolution(uses: [Self.actor: FurnitureUse(
            sitState: state, animationType: 1, entry: 0, furniture: nil
        )], isAvailable: true)
        #expect(adapter.furnitureWorlds.furnitureChange(of: Self.actor) == change)
        idles.isEntryLoadingResult = true
        #expect(adapter.furnitureWorlds.furnitureChange(of: Self.actor) == .readyToSit)
    }

    @Test func aRefusedEntryIsToldApart() {
        var use = FurnitureUse(sitState: .loading, animationType: 1, entry: 0, furniture: nil)
        use.isRefused = true
        idles.furnitureResolution = FurnitureConditionResolution(
            uses: [Self.actor: use], isAvailable: true
        )
        #expect(adapter.furnitureWorlds.furnitureChange(of: Self.actor) == .loading)
    }

    @Test func theClipOfAnInstantExitComesFromTheIdles() {
        #expect(adapter.furnitureWorlds.furnitureInstantExit(of: Self.actor) == nil)
        idles.instantExitMotionResult = AnimationRootMotion(
            duration: 2, translations: [], rotations: []
        )
        #expect(adapter.furnitureWorlds.furnitureInstantExit(of: Self.actor)?.seconds == 2)
    }

    @Test func aStuckActorIsTakenOffWithNoExitClip() {
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        adapter.furnitureWorlds.takeOffFurniture(Self.actor)
        #expect(host.fakeFurniture.vacateCalls == [Self.actor])
        #expect(idles.leaveFurnitureCalls.map(\.exit) == [.instant])
    }

    @Test func aSecondHitAsksForTheQuickExitAgain() {
        adapter.furnitureWorlds.repeatExit(of: Self.actor)
        #expect(idles.leaveFurnitureCalls.map(\.exit) == [.quick])
        #expect(host.fakeFurniture.vacateCalls.isEmpty)
    }

    @Test func aFallingPlayerLeavesTheSeat() {
        host.gameSession = FakeGameSessionPort()
        host.fakeFurniture.occupancies[.player] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        adapter.seating.poses.releaseMovedPlayer()
        #expect(host.fakeFurniture.vacateCalls.isEmpty)
        apply(.knockedDown)
        adapter.seating.poses.releaseMovedPlayer()
        #expect(host.fakeFurniture.vacateCalls == [.player])
        #expect(idles.forgetFurnitureCalls == [.player])
    }
}
