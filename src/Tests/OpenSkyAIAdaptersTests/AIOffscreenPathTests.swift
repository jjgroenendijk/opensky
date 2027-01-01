// The world of an unloaded actor's walk: its navmesh, its path through doors, its patrol line,
// its targets, and its speed. Synthetic records only.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIOffscreenPathTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let bridge = FakePapyrusWorldStateBridgePort()
    private static let actorKey = key(0x20)
    private static let base: UInt32 = 0x600
    private static let house = FormID(0x1234)
    private static let world = FormID(0x3C)
    private static let first: UInt32 = 0x1301
    private static let second: UInt32 = 0x1302
    private static let locked: UInt32 = 0x1303
    private static let owned: UInt32 = 0x1304
    private static let closed: UInt32 = 0x1305
    private static let keyed: UInt32 = 0x1306
    private static let doorKey: UInt32 = 0x200

    init() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        bridge.formIDResolver = FormIDResolver(pluginName: "Test.esm", masters: [])
        host.fakeScripts.bridge = bridge
        adapter = AIWorldAdapter(game: host, stage: nil)
        host.aiRecords = FakeAIRecords()
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        let file = try ESMFile(data: Self.plugin())
        let lookup = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", file)])
        )
        host.fakeStreamer.placedRecords = lookup
        adapter.packageMoves.cellPoints.worldspaces = WorldspaceTree(
            editorIDs: [Self.world: "Tamriel"], parents: [:]
        )
        let marker = try #require(lookup.entry(for: Self.key(Self.first)))
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: marker)
        bridge.placementResult = ReferencePlacement(
            state: ReferenceState(baseline: marker), location: .interior(Self.house)
        )
        host.fakeStreamer.navmeshRoutes = Self.routes(door: Self.owned)
    }

    private static func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: "Test.esm", objectID: objectID)
    }

    private static let outside = OffscreenPlace(
        location: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "tamriel",
        point: SIMD3(10, 10, 0)
    )
    private static let inside = OffscreenPlace(
        location: .interior(house), worldspace: nil, point: SIMD3(80, 0, 0)
    )
    private static let actor = OffscreenActor(
        key: actorKey, base: FormID(base), place: outside
    )

    /// A field and a house, joined by `door`.
    private static func routes(door: UInt32) -> NavmeshRouteMap {
        let inner = FormID(0x1310)
        var field = NavmeshRouteNode(
            navmesh: FormID(0xA), location: .exterior(world: world, x: 0, y: 0)
        )
        field.doors = [FormID(door)]
        var room = NavmeshRouteNode(navmesh: FormID(0xB), location: .interior(cell: house))
        room.doors = [inner]
        return NavmeshRouteMap(nodes: [field, room], doors: [
            FormID(door): NavmeshRouteDoor(
                position: SIMD3(500, 0, 0), destination: inner, arrival: SIMD3(5, 0, 0)
            ),
            inner: NavmeshRouteDoor(
                position: .zero, destination: FormID(door), arrival: SIMD3(450, 0, 0)
            )
        ])
    }

    /// The house: two linked heading markers, and three doors with a lock, with a lock of the
    /// actor's own, and closed to every actor.
    private static func plugin() throws -> Data {
        let fixtures = try CellSceneFixture()
        var idle = Data()
        idle.appendFloat32(12)
        let lock = ESMFixture.field("XLOC", Data([25]) + Data(count: 19))
        let refs = fixtures.refrRecord(
            formID: first, base: 0x34, position: SIMD3(5, 6, 7), rotation: SIMD3(0, 0, 1.5),
            extraFields: ESMFixture.field("XPRD", idle)
                + ESMFixture.field("XLKR", PackageRuntimeFixture.formIDData(second))
        ) + fixtures.refrRecord(formID: second, base: 0x34, position: SIMD3(8, 9, 10))
            + fixtures.refrRecord(formID: locked, base: 0x100, extraFields: lock)
            + fixtures.refrRecord(
                formID: owned, base: 0x100,
                extraFields: lock + PackageRuntimeFixture.formIDField("XOWN", base)
            )
            + fixtures.refrRecord(formID: closed, base: 0x100)
            + fixtures.refrRecord(
                formID: keyed, base: 0x100,
                extraFields: ESMFixture.field(
                    "XLOC", Data([25, 0, 0, 0]) + PackageRuntimeFixture.formIDData(doorKey)
                        + Data(count: 12)
                )
            )
        var flags = Data()
        flags.appendUInt16(Cell.Flags.interior.rawValue)
        let cell = ESMFixture.record(
            "CELL", formID: house.rawValue, data: ESMFixture.field("DATA", flags)
        )
        let persistent = ESMFixture.childGroup(
            parent: house.rawValue, groupType: 8, contents: refs
        )
        let children = ESMFixture.childGroup(
            parent: house.rawValue, groupType: 6, contents: persistent
        )
        let label = Data(count: 4)
        let sub = ESMFixture.group(label: label, groupType: 3, contents: cell + children)
        return ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
            "CELL", contents: ESMFixture.group(label: label, groupType: 2, contents: sub)
        )
    }

    private func path() -> [OffscreenPathPoint]? {
        adapter.worlds.offscreenPath(of: Self.actor, to: Self.inside)
    }

    @Test func aPathLeadsThroughADoorTheActorOwns() throws {
        let path = try #require(path())
        #expect(path.map(\.isArrival) == [false, true, false])
        #expect(path.map(\.place.point) == [SIMD3(450, 0, 0), SIMD3(5, 0, 0), SIMD3(80, 0, 0)])
        #expect(path[0].place.worldspace == "Tamriel")
        #expect(path[1].place.location == .interior(Self.house))
    }

    @Test func aLockWithoutAKeyOrAnUnknownDoorStopsThePath() {
        host.fakeStreamer.navmeshRoutes = Self.routes(door: Self.locked)
        #expect(path() == nil)
        host.fakeWorldState.revisionResult += 1
        host.fakeStreamer.navmeshRoutes = Self.routes(door: 0x1399)
        #expect(path() == nil)
        host.fakeWorldState.revisionResult += 1
        host.fakeStreamer.navmeshRoutes = Self.routes(door: Self.closed)
        #expect(path() != nil, "a door without a lock is open to all")
    }

    /// The search is not run again until a door, a key, or a faction may have changed.
    @Test func aFailedSearchIsRepeatedOnlyAfterAChange() {
        host.fakeStreamer.navmeshRoutes = Self.routes(door: Self.locked)
        #expect(path() == nil)
        host.fakeStreamer.navmeshRoutes = Self.routes(door: Self.closed)
        #expect(path() == nil, "the routes changed without a door change, so nothing searched")
        host.fakeWorldState.revisionResult += 1
        #expect(path() != nil)
        #expect(path() != nil)
    }

    @Test func aKeyInTheInventoryOpensTheLock() {
        host.fakeStreamer.navmeshRoutes = Self.routes(door: Self.keyed)
        #expect(path() == nil)
        host.fakeWorldState.revisionResult += 1
        var context = ConditionContext()
        context.inventory = InventoryConditionResolution(
            counts: [Self.actorKey: [FormID(Self.doorKey): 1]]
        )
        host.fakeRuntimeState.conditionContextResult = context
        #expect(path() != nil)
    }

    /// A save can hold a path that a changed plugin broke.
    @Test func aPathConnectsWhileARouteJoinsItsPoints() throws {
        let path = try #require(path())
        let worlds = adapter.worlds
        #expect(worlds.offscreenPathConnects(path, of: Self.actor))
        let inside = OffscreenPathPoint(place: Self.inside, isArrival: false)
        host.fakeStreamer.navmeshRoutes = Self.routes(door: Self.locked)
        #expect(!worlds.offscreenPathConnects([inside], of: Self.actor))
        var elsewhere = Self.outside
        elsewhere.worldspace = "Sovngarde"
        let lost = OffscreenPathPoint(place: elsewhere, isArrival: false)
        #expect(!worlds.offscreenPathConnects([lost], of: Self.actor))
        host.fakeStreamer.navmeshRoutes = nil
        #expect(!worlds.offscreenPathConnects(path, of: Self.actor))
    }

    /// A loaded reference stands where its cell shows it, in the loaded worldspace.
    @Test func aLoadedTargetStandsInItsLoadedCell() throws {
        let field = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
        host.fakeStreamer.cellLocationResult = field
        let target = try #require(adapter.worlds.offscreenTarget(Self.key(Self.first)))
        #expect(target.place.location == field)
        #expect(target.place.point == SIMD3(5, 6, 7))
    }

    @Test func aPlaceHasANavmeshOnlyWhereTheMapHasOne() {
        let worlds = adapter.worlds
        #expect(worlds.hasOffscreenNavmesh(at: Self.outside))
        #expect(worlds.hasOffscreenNavmesh(at: Self.inside))
        var elsewhere = Self.outside
        elsewhere.worldspace = "Sovngarde"
        #expect(!worlds.hasOffscreenNavmesh(at: elsewhere))
        host.fakeStreamer.navmeshRoutes = nil
        #expect(!worlds.hasOffscreenNavmesh(at: Self.outside))
        #expect(path() == nil)
    }

    @Test func aPatrolFollowsTheLinksWithEachMarkersWait() {
        let start = Package.Target(rawKind: 0, value: Self.first, countOrDistance: 0)
        let stops = adapter.worlds.offscreenPatrol(from: start, actor: Self.actor)
        #expect(stops.map(\.place.point) == [SIMD3(5, 6, 7), SIMD3(8, 9, 10)])
        #expect(stops.map(\.seconds) == [12, 0])
        #expect(stops.first?.place.heading == 1.5)
        host.fakeStreamer.placedRecords = nil
        #expect(adapter.worlds.offscreenPatrol(from: start, actor: Self.actor).isEmpty)
    }

    @Test func aTargetIsGoneOnceItIsDisabled() throws {
        let worlds = adapter.worlds
        let standing = try #require(worlds.offscreenTarget(Self.key(Self.first)))
        #expect(standing.place.point == SIMD3(5, 6, 7))
        #expect(!standing.isGone)
        #expect(!standing.isDead)
        let placement = try #require(bridge.placementResult)
        var state = placement.state
        state.enableState = .disabled
        bridge.placementResult = ReferencePlacement(state: state, location: placement.location)
        #expect(worlds.offscreenTarget(Self.key(Self.first))?.isGone == true)
        bridge.placementResult = nil
        #expect(worlds.offscreenTarget(Self.key(Self.first)) == nil)
    }

    @Test func anActorWithoutARaceWalksAtTheDefaultSpeeds() throws {
        #expect(adapter.worlds.offscreenSpeed(of: Self.actor, runs: false) == 0)
        let records = FakeAIRecords()
        var speeds = Data()
        for value: Float in [1, 2, 3, 4, 80, 370, 7, 8, 9, 10, 11] {
            speeds.appendFloat32(value)
        }
        let type = ESMFixture.record(
            "MOVT", formID: 0x100,
            data: ESMFixture.field("EDID", ESMFixture.zstring("NPC_Default_MT"))
                + ESMFixture.field("SPED", speeds)
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("MOVT", contents: type)
        )
        records.movementTypes = MovementTypeStore(plugins: [("Test.esm", file)])
        host.aiRecords = records
        #expect(adapter.worlds.offscreenSpeed(of: Self.actor, runs: false) == 80)
        #expect(adapter.worlds.offscreenSpeed(of: Self.actor, runs: true) == 370)
    }

    /// An empty alias is the actor's own place; a filled one is where its reference stands.
    @Test func anAliasLocationIsThePlaceOfItsReference() throws {
        let quest = FormID(0x100)
        var actor = Self.actor
        let location = Package.Location(rawKind: 8, value: 3, radius: 500)
        #expect(adapter.worlds.offscreenPlace(of: location, actor: actor) == Self.outside)
        let quests = try QuestFixture.store(QuestFixture.record(
            formID: quest.rawValue,
            fields: QuestFixture.editorID("Camp") + QuestFixture.general(flags: 1)
        ))
        let state = QuestAliasState(fills: [
            QuestAliasFill(aliasID: 3, reference: Self.key(Self.first))
        ])
        let runtime = FakeQuestRuntimePort()
        runtime.aliasResolutionResult = try QuestAliasResolution(
            defaults: quests, tables: [#require(quests.key(for: quest)): state]
        )
        bridge.questRuntime = runtime
        actor.aliasQuest = quest
        let place = try #require(adapter.worlds.offscreenPlace(of: location, actor: actor))
        #expect(place.point == SIMD3(5, 6, 7))
        #expect(place.radius == 500)
        #expect(place.reference?.key == Self.key(Self.first))
        let marker = Package.Location(rawKind: 9, value: 3, radius: 500)
        #expect(adapter.worlds.offscreenPlace(of: marker, actor: actor) == Self.outside)
    }
}

// MARK: - Flight speeds

extension AIOffscreenPathTests {
    /// A MOVT record with the speeds of a walk and a run ahead.
    private static func movementType(
        _ id: UInt32, named name: String, walk: Float, run: Float
    ) -> Data {
        var speeds = Data()
        for value: Float in [1, 2, 3, 4, walk, run, 7, 8, 9, 10, 11] {
            speeds.appendFloat32(value)
        }
        return ESMFixture.record(
            "MOVT", formID: id,
            data: ESMFixture.field("EDID", ESMFixture.zstring(name))
                + ESMFixture.field("SPED", speeds)
        )
    }

    /// Gives the actor a race with `flags`, and with an `FLMV` field when `flying` names one.
    private func loadRace(flags: Race.Flags, flying: UInt32? = nil) throws {
        var data = Data(count: 0x20)
        data.appendUInt32(flags.rawValue)
        data.append(Data(count: 128 - data.count))
        let type = flying.map { ESMFixture.field("FLMV", ESMFixture.u32($0)) } ?? Data()
        let races = try ESMFixture.plugin(records: [ESMFixture.record(
            "RACE", formID: 0x200, data: ESMFixture.field("DATA", data) + type
        )])
        let race = try Race(
            record: ESMFixture.firstRecord(type: "RACE", in: races), localized: false
        )
        let actor = try PackageRuntimeFixture.actorBase(
            id: Self.base, packages: [],
            extraFields: ESMFixture.field("RNAM", ESMFixture.u32(0x200))
        )
        let types = try ESMFixture.plugin(records: [
            Self.movementType(0x100, named: "Dragon_Flying_MT", walk: 2000, run: 7400),
            Self.movementType(0x101, named: "Own_Flying_MT", walk: 500, run: 900)
        ])
        let records = FakeAIRecords()
        records.movementTypes = MovementTypeStore(plugins: [("Test.esm", types)])
        records.actorValueBaselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [Self.base: actor], leveledActors: [:]),
            races: [0x200: race], pluginName: "Test.esm"
        ))
        host.aiRecords = records
    }

    @Test func onlyARaceThatFliesHasAFlightSpeed() throws {
        let worlds = adapter.worlds
        bridge.scriptedStateResult = ScriptedReferenceState()
        #expect(worlds.offscreenFlightSpeed(of: Self.actor, runs: false) == nil)
        try loadRace(flags: [])
        #expect(worlds.offscreenFlightSpeed(of: Self.actor, runs: false) == nil)
        try loadRace(flags: .flies)
        #expect(worlds.offscreenFlightSpeed(of: Self.actor, runs: false) == 2000)
        #expect(worlds.offscreenFlightSpeed(of: Self.actor, runs: true) == 7400)
        try loadRace(flags: .flies, flying: 0x101)
        #expect(worlds.offscreenFlightSpeed(of: Self.actor, runs: false) == 500)
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.allowFlying: false]
        )
        #expect(worlds.offscreenFlightSpeed(of: Self.actor, runs: false) == nil)
    }
}

extension AIOffscreenPathTests {
    /// A dragon drops a grab whose target is unknown, gone, or down but alive.
    @Test func aGrabTargetIsLostOnceItCannotBeCaught() {
        let worlds = adapter.worlds
        let target = Self.key(Self.first)
        #expect(!worlds.packageGrabTargetIsLost(target))
        host.fakeRagdoll.isDownedEssentialResult = true
        #expect(worlds.packageGrabTargetIsLost(target))
        host.fakeRagdoll.isDownedEssentialResult = false
        bridge.placementResult = nil
        #expect(worlds.packageGrabTargetIsLost(target))
    }
}
