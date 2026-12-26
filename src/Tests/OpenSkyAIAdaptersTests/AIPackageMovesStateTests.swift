// The navigation, package move, and package state parts move, place, and read package actors.

import OpenSkyActorsInterface
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct AIPackageMovesStateTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    @Test func navigationForwardsMovesAndHostility() {
        host.fakeStreamer.actors.moveActorResult = .started
        host.fakeStreamer.actors.stopActorResult = true
        host.fakeFactions.hostilityResult = .hostile
        #expect(adapter.worlds.moveActor(Self.actor, to: .zero) == .started)
        #expect(adapter.worlds.stopActor(Self.actor))
        #expect(adapter.worlds.isHostile(Self.actor))
        adapter.worlds.setHostile(false, actor: Self.actor)
        #expect(host.fakeFactions.setHostilityCalls.map(\.hostility) == [.neutral])
        #expect(adapter.worlds.camera == nil)
        #expect(adapter.worlds.animationClips == nil)
    }

    @Test func actorCandidatesComeFromTheActorWorld() {
        host.fakeActorWorld.combatActorsResult = [CombatActorObservation(
            key: Self.actor,
            feet: .one
        )]
        #expect(adapter.worlds.actorCandidates().map(\.key) == [Self.actor])
        #expect(adapter.worlds.actorCandidates().map(\.feet) == [.one])
    }

    @Test func aRiderWithoutAHorseLinkStaysOnFoot() {
        #expect(adapter.worlds.mountPackageActor(Self.actor) == nil)
        #expect(adapter.worlds.packageRide(of: Self.actor) == .over)
        host.fakeVehicleWorld.isGettingOffResult = true
        #expect(adapter.worlds.packageRide(of: Self.actor) == .gettingOff)
        adapter.worlds.dismountPackageActor(Self.actor, atOnce: true)
        #expect(host.fakeVehicleWorld.dismountCalls.map(\.rider) == [Self.actor])
        #expect(host.fakeVehicleWorld.dismountCalls.map(\.atOnce) == [true])
    }

    @Test func aPackageStartLocationIsWhereThePackageWasPicked() {
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .one)
        let location = Package.Location(rawKind: 2, value: 0, radius: 0)
        func place() -> PackagePlace? {
            adapter.worlds.packagePlace(of: location, actor: Self.actor, aliasQuest: nil)
        }
        #expect(place()?.point == .one)
        host.fakePackages.packageStartResult = PackageStart(
            package: FormID(0x100), position: SIMD3(5, 6, 7), space: .interior(FormID(0x900))
        )
        #expect(place()?.point == SIMD3(5, 6, 7))
        #expect(place()?.space == .interior(FormID(0x900)))
    }

    @Test func aLiveTransformPlacesTheActor() {
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .one)
        #expect(adapter.worlds.packageActorPosition(Self.actor) == .one)
        #expect(adapter.worlds.packageActorPosition(.player) == nil)
        #expect(adapter.worlds.furnitureActorPosition(Self.actor) == .one)
        #expect(adapter.furnitureWorlds.furnitureActorPosition(Self.actor) == .one)
    }

    @Test func onlyAnExteriorPackageActorFlies() {
        host.fakeDragonFlightWorld.actorFliesPackagesResult = true
        #expect(adapter.worlds.packageActorFlies(Self.actor))
        #expect(!adapter.worlds.packageActorFlies(.player))
        host.fakeVehicleWorld.isPlayerAIDriven = true
        #expect(adapter.worlds.packageDrivesPlayer)
    }

    @Test func sandboxEndsReleaseTheirMarkers() throws {
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        idles.holdsMarkerResult = true
        #expect(adapter.worlds.packageActorHoldsIdleMarker(Self.actor))
        adapter.worlds.packageSandboxActivityEnded(.idleMarker, actor: Self.actor)
        adapter.worlds.packageSandboxActivityEnded(.wandering, actor: Self.actor)
        adapter.worlds.packageSandboxActivityEnded(.sitting, actor: Self.actor)
        #expect(idles.leaveMarkerCalls.count == 1)
        #expect(idles.allowPreviousMarkerCalls == [Self.actor, Self.actor])
        #expect(idles.stopEatingCalls == [Self.actor, Self.actor])
    }

    /// Only `GetSitting` 3 counts as seated, not the entry clip before it.
    @Test func aSeatedActorEatsThroughTheIdleRuntime() throws {
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        idles.eatResult = .waits
        #expect(adapter.worlds.packageActorEats(Self.actor, .defaultFood) == .waits)
        #expect(idles.eatCalls.map(\.actor) == [Self.actor])
        #expect(idles.eatCalls.allSatisfy { $0.food == nil })
        for (state, sits) in [(FurnitureUse.SitState.loading, false), (.sitting, true)] {
            let use = FurnitureUse(sitState: state, animationType: 1, entry: 0, furniture: nil)
            idles.furnitureResolution = FurnitureConditionResolution(
                uses: [Self.actor: use], records: [:], isAvailable: true
            )
            #expect(adapter.worlds.packageActorIsSeated(Self.actor) == sits)
        }
    }

    @Test func aMoveIsRecordedAndMapped() {
        host.fakeStreamer.actors.moveActorResult = .started
        #expect(adapter
            .worlds.movePackageActor(PackageMove(Self.actor, to: .one, direct: false)) == .started)
        host.fakeStreamer.actors.moveActorResult = .moverCapReached
        #expect(adapter.worlds
            .movePackageActor(PackageMove(Self.actor, to: .one, direct: true)) == .busy)
        #expect(host.fakePackages.recordMoveCalls.map(\.actor) == [Self.actor, Self.actor])
        host.fakeFurniture.isLeavingSeatResult = true
        #expect(adapter.worlds
            .movePackageActor(PackageMove(Self.actor, to: .one, direct: true)) == .busy)
        #expect(adapter.worlds
            .movePackageActor(PackageMove(.player, to: .one, direct: true)) == .failed)
    }

    @Test func withoutScriptsOrSessionPackageReadsAreEmpty() {
        #expect(adapter.worlds.packageAliasStacks().isEmpty)
        #expect(adapter.worlds.packageClock == nil)
        #expect(adapter.worlds.packageResidents() == nil)
        #expect(adapter.worlds.packageActorGait(.player) == nil)
        #expect(adapter.worlds.packageLeveledRoll(of: Self.actor, base: FormID(0x40)) == nil)
        #expect(!adapter.worlds.isAIDisabled(Self.actor))
        #expect(adapter.packageData() == nil)
    }

    /// An actor that arrives on a seat stays on it.
    @Test func aDepartedActorHaltsAndAnArrivedOneStandsUnlessItSits() {
        let actors = host.fakeStreamer.actors
        actors.haltDepartedActorResult = SIMD3(1, 2, 3)
        #expect(adapter.worlds.haltDeparted(Self.actor) == SIMD3(1, 2, 3))
        #expect(actors.haltDepartedActorCalls == [Self.actor])
        adapter.worlds.standArrived(Self.actor)
        #expect(actors.standArrivedActorCalls == [Self.actor])
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(
            seat: PackageSeat(
                furniture: .generated(1), index: 0,
                seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
            ),
            entry: 1
        )
        adapter.worlds.standArrived(Self.actor)
        #expect(actors.standArrivedActorCalls == [Self.actor])
    }

    @Test func activityReadsDeathFirst() {
        #expect(adapter.worlds.packageActorActivity(Self.actor) == .free)
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(adapter.worlds.packageActorActivity(Self.actor) == .dead)
    }

    @Test func theMoverAlwaysHasRoomForThePlayer() {
        let movement = host.fakeStreamer.actors.npcMovement
        movement.hasRoomResult = false
        #expect(adapter.worlds.packageMoverHasRoom(for: .player))
        #expect(!adapter.worlds.packageMoverHasRoom(for: Self.actor))
    }
}

@MainActor
struct AISessionReadsTests {
    private let host = AIHost()

    @Test func theCameraComesFromTheSession() {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: [1, 2, 3], yaw: 0, pitch: 0)
        host.gameSession = session
        let adapter = AIWorldAdapter(game: host, stage: nil)
        #expect(adapter.worlds.camera?.position == [1, 2, 3])
    }
}
