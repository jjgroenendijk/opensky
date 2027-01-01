// Which dead actors outside the loaded area come back by time, and when. Synthetic records
// only. The rules are in docs/skyrim/actors/timed-respawn.md.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AITimedRespawnTests {
    private static let actor = PackageRuntimeFixture.key(0x20)
    private static let house = CellSceneLocation.interior(FormID(0x1234))
    private static let square = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
    private static let left = 100.0

    private let host = AIHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let adapter: AIWorldAdapter
    private var cache: OffscreenHomeCache {
        adapter.worlds.offscreenHomes
    }

    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        host.fakeScripts.bridge = bridge
        host.aiRecords = FakeAIRecords()
        bridge.actorFlagsResult = .respawns
        host.fakeStreamer.placedRecords = try PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", ESMFile(data: Self.plugin()))])
        )
        cache.roster = [Self.actor]
        try place(at: Self.house)
        note(ActorDeathState(isDead: true).erased, CellResetLedger(
            departures: [.interior(FormID(0x1234)): Self.left]
        ).erased)
    }

    /// Tamriel, and a city that uses its sky cell and lists the actor in a location.
    private static func plugin() throws -> Data {
        let fixtures = try CellSceneFixture()
        let worlds = fixtures.worldRecord(formID: 0x3C, editorID: "Tamriel")
            + fixtures.worldRecord(
                formID: 0x500, editorID: "RiftenWorld", parent: 0x3C,
                parentFlags: Worldspace.ParentFlags.useSkyCell.rawValue
            )
            + fixtures.worldRecord(formID: 0x600, editorID: "Blackreach", parent: 0x3C)
        let unique = [UInt32(0x700), 0x20, 0x11].reduce(into: Data()) { $0.appendUInt32($1) }
        return ESMFixture.tes4(masters: []) + ESMFixture.topGroup("WRLD", contents: worlds)
            + ESMFixture.topGroup("LCTN", contents: ESMFixture.record(
                "LCTN", formID: 0x11,
                data: ESMFixture.field("EDID", ESMFixture.zstring("Camp"))
                    + ESMFixture.field("LCUN", unique)
            ))
    }

    private func place(
        at home: CellSceneLocation, worldspace: String? = nil, startsDead: Bool = false
    ) throws {
        var entry = try PackageRuntimeFixture.residentActor(0x20, base: 0x700)
        if startsDead, var placed = entry.placedActor {
            placed.startsDead = true
            entry = RuntimeReferenceEntry(
                key: entry.key, formID: entry.formID, isPersistent: true, record: .actor(placed)
            )
        }
        cache.homes[Self.actor] = PluginPlacement(
            entry: entry, home: home, worldspace: worldspace
        )
    }

    /// The one delta answers for the actor, the player, and the location.
    private func note(_ components: WorldStateComponentValue...) {
        host.fakeWorldState.deltaResult = ReferenceStateDelta(components: Dictionary(
            uniqueKeysWithValues: components.map { ($0.kind, $0) }
        ))
    }

    private func respawns(at hour: Double) -> Bool {
        bridge.respawnActorCalls = []
        adapter.worlds.respawnOffscreenActors(gameSeconds: hour * GameClock.secondsPerHour)
        return bridge.respawnActorCalls == [Self.actor]
    }

    @Test func aDeadActorComesBackAfterTheSetHours() {
        #expect(!respawns(at: 340.9))
        #expect(respawns(at: 341))
        #expect(respawns(at: 341), "the second pass reads the cache")
    }

    @Test func aClearedLocationWaitsLonger() throws {
        let records = FakeAIRecords()
        records.locationStore = try LocationStore(
            plugins: [("Skyrim.esm", ESMFile(data: Self.plugin()))]
        )
        host.aiRecords = records
        note(
            ActorDeathState(isDead: true).erased,
            CellResetLedger(departures: [.interior(FormID(0x1234)): Self.left]).erased,
            ScriptedReferenceState(flags: [ScriptedStateName.cleared: true]).erased
        )
        #expect(!respawns(at: 820))
        #expect(respawns(at: 821))
    }

    @Test func anActorWithoutADepartureHourComesBackAtOnce() {
        note(ActorDeathState(isDead: true).erased)
        #expect(respawns(at: 1))
    }

    @Test func onlyADeadActorWithTheRespawnFlagComesBack() throws {
        let refused: [ActorBase.Flags?] = [
            nil, [], [.respawns, .essential], [.respawns, .protected]
        ]
        for flags in refused {
            bridge.actorFlagsResult = flags
            #expect(!respawns(at: 1000))
        }
        bridge.actorFlagsResult = [.respawns, .unique]
        #expect(respawns(at: 1000))
        try place(at: Self.house, startsDead: true)
        #expect(!respawns(at: 1000))
        try place(at: Self.house)
        note(ActorDeathState(isDead: false).erased)
        #expect(!respawns(at: 1000))
    }

    @Test func aZoneThatNeverResetsKeepsItsDead() {
        cache.neverResets[Self.actor] = true
        #expect(!respawns(at: 1000))
    }

    @Test func aBodyInALoadedInteriorStays() {
        host.fakeStreamer.residentCellLocations = [Self.house]
        #expect(!respawns(at: 1000))
        host.fakeStreamer.residentCellLocations = [.interior(FormID(0x99))]
        #expect(respawns(at: 1000))
    }

    /// The streamer keeps the last worldspace while the player is in an interior.
    @Test func aBodyOutdoorsWaitsUntilItsWorldspaceUnloads() throws {
        try place(at: Self.square, worldspace: "RiftenWorld")
        host.fakeStreamer.residentCellLocations = [Self.house]
        host.fakeStreamer.worldspaceEditorID = "Tamriel"
        #expect(!respawns(at: 1000), "the city uses the persistent cell of Tamriel")
        host.fakeStreamer.worldspaceEditorID = "Blackreach"
        #expect(respawns(at: 1000))
        // A move to another worldspace looks the cell up again.
        try place(at: Self.square, worldspace: "Blackreach")
        #expect(!respawns(at: 1000))
        try place(at: Self.square)
        #expect(respawns(at: 1000), "a body in no known worldspace is not loaded")
    }

    private func isDue(at hour: Double, asListEntry: Bool = false) -> Bool {
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock(
            year: 0, month: 1, day: 1 + Int(hour / 24),
            hour: Float(hour.truncatingRemainder(dividingBy: 24))
        )
        host.gameSession = session
        return adapter.worlds.isDueToRespawn(Self.actor, asListEntry: asListEntry)
    }

    /// An alias also takes an essential, a protected, or a Start Dead actor.
    @Test func anAliasTakesAnEssentialActorThatIsDue() throws {
        bridge.actorFlagsResult = [.respawns, .essential]
        try place(at: Self.house, startsDead: true)
        #expect(!isDue(at: 340))
        #expect(isDue(at: 341))
        cache.neverResets[Self.actor] = true
        #expect(!isDue(at: 341))
    }

    /// The ref type list does not read the Respawn flag.
    @Test func aListEntryNeedsNoRespawnFlag() {
        bridge.actorFlagsResult = []
        #expect(!isDue(at: 700))
        #expect(isDue(at: 341, asListEntry: true))
    }
}
