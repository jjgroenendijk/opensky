import Foundation
import OpenSkyConditions
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyQuestsInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

/// The player stands in the house; the quest target waits in the unloaded cave behind
/// the house's load door.
@MainActor
struct MapQuestRoutesTests {
    private let host = MenuHost()
    private let records = FakeMenuRecords()

    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: id)
    }

    init() throws {
        let plugin = try ESMFile(data: CellSceneFixture().doorPairPlugin())
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        let placements = try [0x210, 0x211, 0x212].map { (id: UInt32) in
            let reference = try #require(lookup.entry(for: Self.key(id))?.placedReference)
            return PersistentPlacement(
                key: Self.key(id), formID: FormID(id), record: .reference(reference),
                actorBase: nil
            )
        }
        records.locationStore = LocationStore(
            index: RecordIndex(plugins: [], recordTypes: []), persistentPlacements: placements
        )
        host.menuRecords = records
        host.fakeStreamer.placedRecords = lookup
        host.fakeStreamer.isInterior = true
        host.fakeStreamer.currentCellLocation = .interior(FormID(0x1000))
    }

    private var target: QuestTargetMarker {
        QuestTargetMarker(text: "Find it", anchor: Self.key(0x212), position: [500, 0, 0])
    }

    @Test
    func anUnloadedTargetStandsWhereItsPluginPlacedIt() {
        let adapter = MapQuestsAdapter(game: host)
        #expect(adapter.unloadedPosition(of: Self.key(0x212)) == [500, 0, 0])
        #expect(adapter.unloadedPosition(of: .player) == nil)
    }

    @Test
    func withoutAPlayerSpaceThereIsNoWayOut() {
        let adapter = MapQuestsAdapter(game: host)
        #expect(adapter.exitArrival(into: "Tamriel", from: .zero) == nil)
    }

    @Test
    func aTargetBehindADoorPointsAtTheDoor() throws {
        let adapter = MapQuestsAdapter(game: host)
        let routed = try #require(adapter.routed(target, from: .zero))
        #expect(routed.isDoor)
        #expect(routed.position == [100, 0, 0])
        #expect(adapter.routes.routes.count == 1)
        #expect(adapter.routed(target, from: .zero)?.isDoor == true)
    }

    @Test
    func aMoveForgetsTheRoutes() {
        let adapter = MapQuestsAdapter(game: host)
        _ = adapter.routed(target, from: .zero)
        host.fakeStreamer.lastDoorArrival = .one
        _ = adapter.routed(target, from: .zero)
        #expect(adapter.routes.arrival == .one)
        #expect(adapter.routes.routes.count == 1)
    }

    @Test
    func aTargetInThePlayersSpaceKeepsItsMarker() {
        host.fakeStreamer.currentCellLocation = .interior(FormID(0x2000))
        let routed = MapQuestsAdapter(game: host).routed(target, from: .zero)
        #expect(routed == target)
    }

    @Test
    func withoutARouteTheMarkerIsHidden() {
        host.fakeStreamer.isInterior = false
        host.fakeStreamer.worldspaceEditorID = "Tamriel"
        #expect(MapQuestsAdapter(game: host).routed(target, from: .zero) == nil)
    }

    @Test
    func withoutAPlayerPositionNothingIsRouted() {
        #expect(MapQuestsAdapter(game: host).routed(target, from: nil) == target)
    }

    @Test
    func aMovedTargetIsInItsNewSpace() throws {
        let lookup = try #require(host.fakeStreamer.placedRecords)
        let adapter = MapQuestsAdapter(game: host)
        host.fakeWorldState.componentResult = ReferenceRelocation(
            location: .interior(FormID(0x1000))
        )
        #expect(adapter
            .unloadedSpace(of: Self.key(0x212), lookup: lookup) == .interior(FormID(0x1000)))
        host.fakeWorldState.componentResult = ReferenceRelocation(
            location: .exterior(CellCoordinate(x: 1, y: 2)), worldspace: "Tamriel"
        )
        #expect(adapter.unloadedSpace(of: Self.key(0x212), lookup: lookup) == .world("Tamriel"))
    }

    /// A locked house door asks for the player's key and lockpicks, once per plan.
    @Test
    func aLockedDoorAsksForTheKeyAndTheLockpick() throws {
        var lock = Data([25, 0, 0, 0])
        lock.appendUInt32(0x77)
        lock.append(Data(count: 12))
        let plugin = try ESMFile(data: CellSceneFixture().doorPairPlugin(lock: lock))
        host.fakeStreamer.placedRecords = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        records.lockpickItem = FormID(0xA)
        _ = MapQuestsAdapter(game: host).routed(target, from: .zero)
        #expect(host.fakeRuntimeState.conditionContextCalls.count == 1)
    }

    /// A leveled lock of 25 in a zone from level 30 shows 55, loaded or not.
    @Test(arguments: [true, false])
    func aLeveledLockTakesTheLevelOfItsEncounterZone(isLoaded: Bool) throws {
        var lock = Data([25, 0, 0, 0])
        lock.appendUInt32(0)
        lock.append(4)
        lock.append(Data(count: 11))
        var link = Data()
        link.appendUInt32(0x900)
        let zone = ESMFixture.record("ECZN", formID: 0x900, data: ESMFixture.field(
            "DATA", Data(count: 8) + Data([0xFF, 30, 0, 0])
        ))
        let plugin = try ESMFile(data: CellSceneFixture().doorPairPlugin(
            lock: lock, houseDoorFields: ESMFixture.field("XEZN", link)
        ) + ESMFixture.topGroup("ECZN", contents: zone))
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        let door = try #require(lookup.teleportDoor(Self.key(0x210)))
        let baselines = ActorValueBaselineResolver(playerLevel: PlayerLevelSource(5))
        let runtime = FakeActorValueRuntimePort()
        runtime.baselinesValue = baselines
        host.fakeActorValues.runtime = runtime
        if isLoaded {
            let cell = CellSceneLocation.interior(FormID(0x1000))
            host.fakeStreamer.cellLocationResult = cell
            let recorded = try #require(lookup.encounterZone(of: door))
            baselines.leveling.placements.record(cell: cell, zone: recorded)
        }
        let check = MapQuestsAdapter.DoorPassCheck(
            adapter: MapQuestsAdapter(game: host), lookup: lookup
        )
        #expect(check.lock(of: door)?.level == 55)
    }

    /// The house's navmesh lists the house door; its route map place is off the plugin's,
    /// so a marker there shows the navmesh search found the route.
    private static let navmeshDoor: SIMD3<Float> = [111, 0, 0]

    private func useNavmeshes(houseDoorFields: Data = Data(), lock: Data? = nil) throws {
        let plugin = try ESMFile(data: CellSceneFixture().doorPairPlugin(
            lock: lock, houseDoorFields: houseDoorFields
        ))
        host.fakeStreamer.placedRecords = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        var house = NavmeshRouteNode(
            navmesh: FormID(0x800),
            location: .interior(cell: FormID(0x1000))
        )
        house.doors = [FormID(0x210)]
        var cave = NavmeshRouteNode(
            navmesh: FormID(0x801),
            location: .interior(cell: FormID(0x2000))
        )
        cave.doors = [FormID(0x211)]
        host.fakeStreamer.navmeshRoutes = NavmeshRouteMap(nodes: [house, cave], doors: [
            FormID(0x210): NavmeshRouteDoor(position: Self.navmeshDoor, destination: FormID(0x211)),
            FormID(0x211): NavmeshRouteDoor(position: .zero, destination: FormID(0x210))
        ])
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
    }

    private static var keyLock: Data {
        var lock = Data([255, 0, 0, 0])
        lock.appendUInt32(0x77)
        lock.append(Data(count: 12))
        return lock
    }

    private static func owner(_ id: UInt32, rank: UInt32? = nil) -> Data {
        var xown = Data()
        xown.appendUInt32(id)
        var fields = ESMFixture.field("XOWN", xown)
        if let rank {
            var xrnk = Data()
            xrnk.appendUInt32(rank)
            fields += ESMFixture.field("XRNK", xrnk)
        }
        return fields
    }

    @Test
    func theNavmeshSearchRunsFirst() throws {
        try useNavmeshes()
        let routed = try #require(MapQuestsAdapter(game: host).routed(target, from: .zero))
        #expect(routed.position == Self.navmeshDoor)
        #expect(routed.mapPosition == target.position)
    }

    /// The navmesh search refuses a door the player may not pass; the door search
    /// still leads through it when no other route exists.
    @Test
    func aDoorThePlayerMayNotPassFallsBackToTheDoorSearch() throws {
        try useNavmeshes(lock: Self.keyLock)
        let routed = try #require(MapQuestsAdapter(game: host).routed(target, from: .zero))
        #expect(routed.position == [100, 0, 0])
    }

    @Test
    func aLockedDoorOfThePlayersOwnHouseIsPassable() throws {
        try useNavmeshes(houseDoorFields: Self.owner(0x7), lock: Self.keyLock)
        let routed = MapQuestsAdapter(game: host).routed(target, from: .zero)
        #expect(routed?.position == Self.navmeshDoor)
    }

    @Test
    func aFactionDoorIsPassableAtTheNeededRank() throws {
        try useNavmeshes(houseDoorFields: Self.owner(0x900, rank: 2), lock: Self.keyLock)
        let faction = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x900)
        host.fakeFactions.membershipsResult = ActorFactionState(memberships: [
            ActorFactionMembership(faction: faction, rank: 1)
        ])
        #expect(MapQuestsAdapter(game: host).routed(target, from: .zero)?.position == [100, 0, 0])
        host.fakeFactions.membershipsResult = ActorFactionState(memberships: [
            ActorFactionMembership(faction: faction, rank: 2)
        ])
        #expect(MapQuestsAdapter(game: host).routed(target, from: .zero)?.position == Self
            .navmeshDoor)
    }

    /// A tracked quest whose shown objective names the cave static: the map gets the
    /// house door.
    @Test
    func aTrackedTargetInTheCaveShowsTheHouseDoor() throws {
        let quest = try QuestFixture.quest(
            fields: QuestFixture.objective(10) + QuestFixture.target(alias: 1)
        )
        let runtime = FakeQuestRuntimePort()
        runtime.trackedQuestsResult = [quest]
        runtime.stateOfResult = QuestRuntimeState(
            isRunning: true, objectives: [QuestObjectiveState(index: 10, isDisplayed: true)]
        )
        runtime.aliasReferenceResult = Self.key(0x212)
        runtime.questsValue = QuestStore(
            quests: [quest], resolver: FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        )
        host.fakeJournal.runtime = runtime
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        #expect(MapWorldAdapter(game: host).questTargets.map(\.isDoor) == [false])
        let markers = MapWorldAdapter(game: host).quests.questTargets(from: .zero)
        #expect(markers.map(\.position) == [[100, 0, 0]])
        #expect(markers.map(\.isDoor) == [true])
    }
}
