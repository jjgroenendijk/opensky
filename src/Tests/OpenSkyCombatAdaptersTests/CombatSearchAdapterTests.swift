// The ground, the doors, and the fade of a combat search, and the door of a flight
// (docs/skyrim/combat/search.md, docs/skyrim/combat/fleeing.md#the-door).

import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct CombatSearchAdapterTests {
    private static let foe = ReferenceKey.generated(1)
    private static let plugin = "skyrim.esm"
    private static let near = ReferenceKey.plugin(name: plugin, objectID: 0x210)
    private static let nearID = FormID(0x210)
    private static let farPoint = SIMD3<Float>(500, 0, 0)

    private let host = CombatHost()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    /// Two linked doors in one interior cell; the fake streamer shows the near one.
    private func placeDoors() throws {
        let lookup = try CellSceneFixture.linkedDoors(farPoint: Self.farPoint)
        host.fakeStreamer.placedRecords = lookup
        host.fakeStreamer.referenceEntryFormIDResult = lookup.entry(for: Self.near)
        let scene = FakeCellScenePort()
        scene.doors = [PlacedDoor(reference: Self.nearID, position: .zero, destination: nil)]
        host.fakeStreamer.interiorScene = scene
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: .zero
        )
    }

    @Test func theGroundIsReadFromTheStreamer() {
        let actors = host.fakeStreamer.actors
        let search = adapter.search
        host.fakeStreamer.isInterior = true
        #expect(search.isIndoors)
        #expect(search.tiles(in: NavigationSearchArea(centre: .zero, radius: 64)).isEmpty)
        #expect(actors.npcSearchTilesCalls.map(\.radius) == [64])
        #expect(search.seenTiles(of: [], by: NavigationSearchEye(feet: .zero, facing: 0)).isEmpty)
        #expect(actors.npcSeenTilesCalls.map(\.reach) == [NavigationSearchEye.reach])
        actors.npcGroundResult = .one
        #expect(search.ground(under: .zero) == .one)
        actors.npcHasClearWalkResult = true
        #expect(search.hasClearWalk(from: .zero, to: .one))
    }

    @Test func aHuntSetsTheRulesOfTheSpotSearch() throws {
        let actors = host.fakeStreamer.actors
        actors.npcFirstSpotResult = .one
        var hunt = CombatSearchHunt()
        hunt.area = CombatWalk.Zone(centre: .zero, radius: 300, cost: 1)
        hunt.avoids = [CombatWalk.Zone(centre: .one, radius: 64, cost: 4)]
        hunt.estimate = .toward(.one)
        hunt.takesNearest = true
        #expect(adapter.search.spot(for: Self.foe, hunt) { _ in true } == .one)
        let search = try #require(actors.npcFirstSpotCalls.first?.search)
        #expect(search.zones.map(\.radius) == [64])
        #expect(search.rules.area?.radius == 300)
        #expect(search.estimate == .toward(.one))
        #expect(search.takesNearest)
    }

    @Test func theDoorsOfTheLoadedCellsAreListed() throws {
        try placeDoors()
        #expect(adapter.search.doors(for: Self.foe).map(\.key) == [Self.near])
        host.fakeEffectsWorld.raceResult = try FakeCombatRecords.race(
            formID: 0x40, flags: .neverOpensDoors
        )
        #expect(adapter.search.doors(for: Self.foe).isEmpty)
    }

    @Test func aFleeingActorLeavesByALoadDoorOfItsZone() throws {
        #expect(adapter.flight.doors(for: Self.foe).isEmpty)
        let elsewhere = CombatSearchDoor(key: Self.foe, place: .zero, standing: .zero)
        #expect(!adapter.flight.leave(Self.foe, by: elsewhere))
        try placeDoors()
        let door = try #require(adapter.flight.doors(for: Self.foe).first)
        #expect(door.key == Self.near)
        host.fakeStreamer.actors.moveActorResult = .started
        #expect(adapter.flight.leave(Self.foe, by: door))
        let request = try #require(host.fakeStreamer.actors.moveActorCalls.last)
        #expect(request.gait == .run)
        #expect(request.targetSpace == .interior(FormID(0x1000)))
    }

    @Test func aFleeingActorPicksAWayAndCallsOut() {
        host.fakeStreamer.actors.npcFirstReachedResult = 1
        let zone = CombatWalk.Zone(centre: .zero, radius: 80, cost: 2)
        #expect(adapter.flight.firstReached(
            of: Self.foe, among: [.zero, .one], avoiding: [zone]
        ) == 1)
        #expect(host.fakeStreamer.actors.npcFirstReachedCalls.first?.zones.map(\.radius) == [80])
        adapter.flight.sayFleeLine(Self.foe, to: .player)
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.subtype) == ["FLEE"])
    }

    @Test func aSearcherThatLeftFadesOutAndComesBack() {
        adapter.search.fadeOut(Self.foe)
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        adapter.search.fadeOut(Self.foe)
        #expect(bridge.fadeBodyOutCalls.map(\.seconds) == [0.5])
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: .one
        )
        adapter.search.comeBack(Self.foe)
        #expect(bridge.fadeBodyBackInCalls == [Self.foe])
        #expect(host.fakeStreamer.actors.restActorCalls.map(\.actor) == [Self.foe])
    }
}
