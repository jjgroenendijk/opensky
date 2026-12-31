// The parts the AI adapters keep their narrower jobs in answer through their owners.

import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerception
import OpenSkyPerceptionInterface
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct AIAdapterPartsTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let chair = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
    private static let seat = PackageSeat(
        furniture: chair,
        index: 0,
        seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
    )

    init() {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    @Test func onlyAnObjectOrReferenceSelectorNamesAForm() {
        let references = adapter.packageActs.references
        #expect(references
            .selectedForm(Package.Target(rawKind: 2, value: 10, countOrDistance: 0)) == nil)
        #expect(references
            .selectedForm(Package.Target(rawKind: 1, value: 10, countOrDistance: 0)) == nil)
    }

    /// An NPC seen by others is as hard to detect as its own perks make it.
    @Test func anNPCsOwnPerksChangeItsDetectionTraits() {
        host.fakePerks.modifiedValueAtOnGivenResult = 0.25

        let traits = AIDetectionSenseAdapter(game: host, light: DetectionLightMemory())
            .actorDetectionTraits(of: Self.actor, middle: .zero)

        #expect(traits.lightLevel == 100)
        #expect(traits.perkedLight == DetectionPerkedLight(plain: 0.25, withNightEye: 0.25))
        #expect(traits.sneakSkill == 0.25)
        #expect(traits.movementMultiplier == 0.25)
        let calls = host.fakePerks.modifiedValueAtOnGivenCalls
        #expect(calls.map(\.entryPoint) == [
            .modDetectionSneakSkill, .modDetectionMovement, .modDetectionLight, .modDetectionLight
        ])
        #expect(calls.allSatisfy { $0.key == Self.actor })
    }

    @Test func withoutScriptsAPackageTargetHasNoKey() {
        let target = Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
        #expect(adapter.packageMoves.places.packageTargetKey(target, aliasQuest: nil) == nil)
    }

    /// A package that names `PlayerRef` targets the one player identity, whose position
    /// the follow procedure can read.
    @Test func aPackageTargetOnPlayerRefIsThePlayer() {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.formIDResolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        host.fakeScripts.bridge = bridge
        let target = Package.Target(rawKind: 0, value: 0x14, countOrDistance: 0)
        #expect(adapter.packageMoves.places.packageTargetKey(target, aliasQuest: nil) == .player)
    }

    @Test func theWorldsForwardActivationAndSituations() {
        #expect(adapter.worlds.activate(Self.actor, by: Self.actor) == .failed)
        #expect(adapter.worlds.packageSituations(of: []).isEmpty)
    }

    @Test func withoutRecordsOrScriptsTheOffscreenWorldIsEmpty() {
        let worlds = adapter.worlds
        let place = OffscreenPlace(
            location: .exterior(CellCoordinate(x: 40, y: -24)), worldspace: "RiftenWorld",
            point: .zero
        )
        let actor = OffscreenActor(key: Self.actor, base: FormID(0x600), place: place)
        #expect(worlds.offscreenActors().isEmpty)
        #expect(worlds.offscreenArrival(Self.actor) == nil)
        #expect(worlds.offscreenArrival(.player) == nil)
        #expect(!worlds.isLoaded(place))
        for kind: Int32 in [0, 1, 3, 4, 6] {
            let location = Package.Location(rawKind: kind, value: 0x700, radius: 0)
            #expect(worlds.offscreenPlace(of: location, actor: actor) == nil)
        }
        worlds.placeOffscreenActor(Self.actor, at: place)
        #expect(host.fakeWorldState.setCalls.isEmpty)
    }

    /// An actor of no plugin home leaves no lock list behind; it is still placed and moved.
    @Test func placingAnOffscreenActorWritesItsPlaceAndMovesIt() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        let place = OffscreenPlace(
            location: .exterior(CellCoordinate(x: 40, y: -24)), worldspace: "RiftenWorld",
            point: SIMD3(1, 2, 3)
        )
        adapter.worlds.placeOffscreenActor(Self.actor, at: place)
        #expect(host.fakeWorldState.setCalls.map(\.key) == [Self.actor])
        #expect(bridge.relocateKeyToWorldspaceCalls.map(\.location) == [place.location])
    }

    @Test func aPlayerAtRestMakesNoActionSound() {
        let traits = adapter.frames.detectionSense.playerDetectionTraits(middle: .zero)
        #expect(traits.actionSound == 0)
        #expect(traits.sizeFactor == 1)
        #expect(traits.interiorLightCap == .infinity)
        #expect(!adapter.frames.detectionSense.hasNightEye(.player))
    }

    @Test func withoutACameraThereIsNoGroundTarget() {
        let followers = FollowerCommandWorldAdapter(game: host, stage: nil)
        #expect(followers.checks.groundTarget() == nil)
    }

    @Test func anActorSeatsStandsAndRestsThroughThePoses() {
        let occupancy = FurnitureOccupancy(seat: Self.seat, entry: 1)
        let pose = FurniturePose(root: [10, 0, 0], heading: 0)
        adapter.furnitureWorlds.placeSeated(Self.actor, in: occupancy)
        adapter.furnitureWorlds.placeStanding(Self.actor, from: occupancy, exit: .normal)
        adapter.furnitureWorlds.moveFurnitureActor(Self.actor, to: pose)
        adapter.furnitureWorlds.finishStanding(Self.actor, at: pose)
        #expect(host.fakeStreamer.actors.restActorCalls.map(\.actor) == [
            Self.actor,
            Self.actor,
            Self.actor
        ])
    }

    /// An instant entry plays the instant idle. Without one the actor leaves the furniture.
    @Test(arguments: [true, false])
    func anInstantEntryPlaysNoEntryClip(hasIdle: Bool) {
        let idles = FakeIdlePort()
        idles.enterFurnitureInstantlyResult = hasIdle
        host.fakeIdleWorld.idles = idles
        let occupancy = FurnitureOccupancy(seat: Self.seat, entry: 1, isInstant: true)
        adapter.furnitureWorlds.placeSeated(Self.actor, in: occupancy)
        #expect(idles.enterFurnitureCalls.isEmpty)
        #expect(host.fakeFurniture.vacateCalls == (hasIdle ? [] : [Self.actor]))
        #expect(host.fakeStreamer.actors.restActorCalls.count == (hasIdle ? 1 : 0))
    }

    @Test func withoutScriptsAPackageNamesNoPlaceOrReference() {
        let location = Package.Location(rawKind: 0, value: 0x700, radius: 0)
        let target = Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
        #expect(adapter.worlds
            .packagePlace(of: location, actor: Self.actor, aliasQuest: nil) == nil)
        #expect(adapter.worlds
            .packagePatrolPath(from: target, actor: Self.actor, aliasQuest: nil) == nil)
        #expect(adapter.worlds
            .packageSkyMarkers(from: target, actor: Self.actor, aliasQuest: nil).isEmpty)
        #expect(adapter.worlds
            .packagePatrolMarkers(from: target, actor: Self.actor, aliasQuest: nil).isEmpty)
        #expect(!adapter.worlds.packageHasEndHeading(Self.actor))
        #expect(adapter.worlds.packageReference(target, actor: Self.actor, aliasQuest: nil) == nil)
        #expect(!adapter.worlds.isWithin(location, actor: Self.actor))
        #expect(adapter.worlds.packageAliasStacks().isEmpty)
    }

    @Test func withoutScriptsCastsShoutsAndFindsFail() {
        let target = Package.Target(rawKind: 1, value: 0x701, countOrDistance: 0)
        #expect(adapter.worlds
            .packageAction(.cast(target, at: Self.actor), actor: Self.actor) == .failed)
        #expect(adapter.worlds
            .packageAction(
                .shout(target, at: Self.actor, options: ShoutPackageOptions()), actor: Self.actor
            ) == .failed)
        let find = PackageAction.find(target, center: .zero, radius: 0)
        #expect(adapter.worlds.packageAction(find, actor: Self.actor) == .found([]))
        let weapons = Package.Target(rawKind: 2, value: 11, countOrDistance: 0)
        let findWeapon = PackageAction.find(weapons, center: .zero, radius: 0)
        #expect(adapter.worlds.packageAction(findWeapon, actor: Self.actor) == .found([]))
    }

    @Test func aPackageNearTheActorUsesItsLivePosition() {
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .one)
        let places = adapter.packageMoves.places
        let nearSelf = Package.Location(rawKind: 12, value: 0, radius: 5)
        #expect(places.packagePlace(of: nearSelf, actor: Self.actor, aliasQuest: nil)?
            .point == .one)
        let editor = Package.Location(rawKind: 3, value: 0, radius: 5)
        #expect(places.packagePlace(of: editor, actor: Self.actor, aliasQuest: nil) == nil)
        host.fakeStreamer.actors.npcTransformResult = nil
        #expect(adapter.packageMoves.packageActorPosition(Self.actor) == nil)
    }

    @Test func anActorWithNoMoverIsWhereTheWorldStatePutIt() {
        host.fakeWorldState.componentResult = ReferenceTransformOverride(position: [5, 6, 7])
        #expect(adapter.packageMoves.packageActorPosition(Self.actor) == [5, 6, 7])
    }

    @Test func aCameraOverEmptyGroundCommandsNothing() {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: [1, 2, 3], yaw: 0, pitch: 0)
        host.gameSession = session
        host.fakeFollowerCommands.isChoosing = true
        host.fakeFollowerCommands.settingsValue = .vanilla
        let followers = FollowerCommandWorldAdapter(game: host, stage: nil)
        #expect(followers.takeActivation())
        #expect(host.fakeFollowerCommands.commandCalls.count == 1)
    }

    @Test func aSeatIsTakenByWalkingInOrAtOnce() {
        adapter.worlds.seatPackageActor(Self.actor, in: Self.seat, instantly: true)
        #expect(host.fakeFurniture.sitInstantlyCalls.map(\.actor) == [Self.actor])
        #expect(host.fakeFurniture.sitCalls.isEmpty)
        adapter.worlds.seatPackageActor(Self.actor, in: Self.seat, instantly: false)
        #expect(host.fakeFurniture.sitCalls.map(\.actor) == [Self.actor])
    }

    @Test func thePlaceASandboxLeftIsKeptOrLost() throws {
        let worlds = adapter.worlds
        let marker = SandboxHeldPlace.idleMarker(Self.chair, at: .zero)
        host.fakeFurniture.holdsResult = true
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        idles.keepsMarkerResult = false
        #expect(worlds.packagePlaceLeft(.seat(Self.seat), by: Self.actor) == .held)
        #expect(worlds.packagePlaceLeft(marker, by: Self.actor) == .lost)
        host.fakeFurniture.isLeavingSeatResult = true
        #expect(worlds.packagePlaceLeft(marker, by: Self.actor) == .gettingUp)
    }

    @Test func aTeleportedPlayerLeavesTheSeat() throws {
        let session = FakeGameSessionPort()
        host.gameSession = session
        host.fakeFurniture.occupancies[.player] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        adapter.seating.poses.releaseMovedPlayer()
        #expect(host.fakeFurniture.vacateCalls == [.player])
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        #expect(idles.leaveFurnitureCalls.map(\.actor) == [.player])
    }

    /// The clips of the way into a seat load while the actor walks there.
    @Test func aReservedSeatAsksForItsEntryClips() throws {
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        host.fakeFurniture.reserveResult = Self.seat
        idles.planFurnitureResult = FurnitureUse(
            sitState: .readyToSit, animationType: 1, entry: 4 << 16, furniture: Self.chair
        )
        let seat = adapter.worlds.packageSeat(in: Self.chair, actor: Self.actor, animation: 1)
        #expect(seat == Self.seat)
        host.fakeFurniture.sandboxSeatResult = Self.seat
        #expect(adapter.worlds.packageSandboxSeat(
            for: Self.actor, in: Self.chair, index: 0
        ) == Self.seat)
        #expect(idles.planFurnitureCalls.map(\.uses.first?.furniture) == [Self.chair, Self.chair])
        #expect(host.fakeFurniture.planEntryCalls.map(\.entry) == [4, 4])
        adapter.worlds.unseatPackageActor(Self.actor, from: nil)
        #expect(idles.planFurnitureCalls.last?.uses.isEmpty == true)
    }

    @Test func thePlayerUsesOnlyTheFurnitureItSitsIn() {
        #expect(!adapter.worlds.isPlayerUsing(Self.chair))
        host.fakeFurniture.occupancies[.player] = FurnitureOccupancy(seat: Self.seat, entry: 1)
        #expect(adapter.worlds.isPlayerUsing(Self.chair))
        #expect(!adapter.worlds.isPlayerUsing(Self.actor))
    }

    @Test func aSeatedPlayerIsPlacedOnThePose() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        adapter.furnitureWorlds.moveFurnitureActor(
            .player,
            to: FurniturePose(root: [10, 0, 0], heading: 0)
        )
        #expect(session.seatPlayerCalls.count == 1)
    }

    @Test func aFinishedRootMotionReportsItsEnd() throws {
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        #expect(adapter.furnitureWorlds.furnitureMotion(of: Self.actor) == nil)
        let motion = AnimationRootMotion(duration: 1, translations: [], rotations: [])
        idles.rootMotionResult = (motion: motion, elapsed: 2)
        #expect(adapter.furnitureWorlds.furnitureMotion(of: Self.actor)?.isFinished == true)
    }
}

@MainActor
struct PackageLocationRadiusTests {
    private typealias Places = AIPackageMovesAdapter.Places

    private static func radius(kind: Int32, radius: Int32) -> Int32 {
        Places.radius(of: Package.Location(rawKind: kind, value: 0, radius: radius))
    }

    @Test func aCellIgnoresItsRadiusAndKindsTwoAndThreeUseAtLeastAHundred() {
        #expect(Self.radius(kind: 1, radius: 500) == 0)
        #expect(Self.radius(kind: 2, radius: 20) == 100)
        #expect(Self.radius(kind: 3, radius: 250) == 250)
        #expect(Self.radius(kind: 0, radius: 20) == 20)
    }
}
