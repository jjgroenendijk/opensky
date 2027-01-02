// A condition on an actor in an unloaded cell reads its records and its saved changes.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct UnloadedActorStatesTests {
    private static let far = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    private let host = SessionHost()
    private let values = FakeActorValueRuntimePort()

    init() {
        values.baselineResult = ActorValueBaseline(
            maximums: ActorValues(health: 50, magicka: 60, stamina: 70),
            regenPercentPerSecond: .zero, level: 7, race: FormID(0x30), isFemale: true
        )
        values.currentResult = ActorValues(health: 40, magicka: 60, stamina: 70)
        values.maximumsResult = ActorValues(health: 50, magicka: 60, stamina: 70)
        host.fakeActorValues.runtime = values
    }

    private func place(startsDead: Bool = false) throws {
        host.fakeStreamer.pluginPlacementResult = try PluginPlacement(
            entry: RuntimeReferenceEntry(
                key: Self.far, formID: FormID(0x20), isPersistent: true,
                record: .actor(PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
                    "ACHR", formID: 0x20, flags: startsDead ? 0x200 : 0,
                    data: ESMFixture.field("NAME", ESMFixture.u32(0x10))
                        + ESMFixture.field("DATA", Data(count: 24))
                ))))
            ),
            home: .interior(FormID(1))
        )
    }

    private var state: ActorConditionState? {
        let adapter = RuntimeStateWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        return UnloadedActorStates(game: host, inventoryFacts: adapter.inventoryFacts)
            .state(of: Self.far, values: values)
    }

    @Test func aKeyOfNoPlacedActorHasNoState() {
        #expect(state == nil)
    }

    @Test func aFarActorAnswersFromItsRecordsAndValues() throws {
        try place()
        let state = try #require(state)
        #expect(!state.isDead)
        #expect(state.level == 7)
        #expect(state.race == FormID(0x30))
        #expect(state.isFemale == true)
        #expect(state.current.health == 40)
        #expect(state.combatActivity == .notFighting)
        #expect(state.weaponDrawState == .sheathed)
        #expect(state.leftHandOut == .nothing)
        #expect(state.isSneaking == false)
        #expect(values.baselineCalls.first?.cell == .interior(FormID(1)))
    }

    @Test func aFarActorThatWasKilledIsDead() throws {
        try place()
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(state?.isDead == true)
    }

    /// The record alone gives no mark: the last time at the High level does.
    @Test func aFarActorHasTheMarksItsUnloadStored() throws {
        try place()
        values.baselineResult?.recordFlags = [.essential, .unique]
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.actorFlagsResult = [.essential, .unique]
        bridge.scriptedStateResult = ScriptedReferenceState()
        host.fakeScripts.bridge = bridge
        #expect(state?.recordFlags == [.unique])
        var stored = ScriptedReferenceState()
        stored.setFlag(ScriptedStateName.essentialMark, true)
        bridge.scriptedStateResult = stored
        #expect(state?.recordFlags == [.unique, .essential])
        stored.setFlag(ScriptedStateName.protectedMark, true)
        bridge.scriptedStateResult = stored
        #expect(state?.recordFlags?.contains(.protected) == true)
    }

    @Test func anActorOfALoadedCellNeedsNoLookup() {
        let near = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
        var known = ActorConditionState(
            current: .zero, maximums: .zero, isDead: true, combatActivity: .notFighting
        )
        known.level = 3
        let resolution = ActorStateResolution(states: [near: known]) { key in
            key == Self.far ? known : nil
        }
        #expect(resolution.state(for: near)?.isDead == true)
        #expect(resolution.state(for: Self.far)?.level == 3)
        #expect(resolution.state(for: .player) == nil)
    }

    @Test func aFarActorKeepsItsSpellListOnly() throws {
        try place()
        let spell = ReferenceKey.plugin(name: "base.esm", objectID: 0x40)
        let actor = try #require(UnloadedActor(key: Self.far, streamer: host.fakeStreamer))
        #expect(actor.magic(in: host.fakeMagic) == nil)
        let resolution = MagicConditionResolution().lookingElsewhere { key in
            key == Self.far ? MagicConditionState(knownSpells: [spell]) : nil
        }
        #expect(resolution.state(of: Self.far)?.knownSpells == [spell])
        #expect(resolution.state(of: .player) == nil)
    }

    /// A search asks about each actor once per alias, and a lookup reads many records.
    @Test func aLookupElsewhereReadsEachActorOnce() {
        let counter = LookupCounter()
        let magic = MagicConditionResolution().lookingElsewhere { key in
            counter.asked.append(key)
            return key == Self.far ? MagicConditionState(knownSpells: []) : nil
        }
        for _ in 0 ..< 3 {
            #expect(magic.state(of: Self.far) != nil)
            #expect(magic.state(of: .player) == nil)
        }
        #expect(counter.asked == [Self.far, .player])

        counter.asked = []
        let actors = ActorStateResolution(states: [:]) { key in
            counter.asked.append(key)
            guard key == Self.far else { return nil }
            var state = ActorConditionState(
                current: .zero, maximums: .zero, isDead: false, combatActivity: .notFighting
            )
            state.raceKeywords = [FormID(0x13794)]
            state.actorKeywords = [FormID(0x13796)]
            return state
        }
        for _ in 0 ..< 3 {
            #expect(actors.keywords(of: Self.far) == [FormID(0x13796), FormID(0x13794)])
            #expect(actors.keywords(of: .player) == nil)
        }
        #expect(counter.asked == [Self.far, .player])
    }

    @MainActor
    private final class LookupCounter {
        var asked: [ReferenceKey] = []
    }

    @Test func anIndexLooksElsewhereByKeyOnly() throws {
        try place()
        let entry = try #require(host.fakeStreamer.pluginPlacementResult?.entry)
        let index = RuntimeReferenceIndex(entries: []).lookingElsewhere { key in
            key == Self.far ? entry : nil
        }
        #expect(index[Self.far]?.formID == FormID(0x20))
        #expect(index[.player] == nil)
        #expect(index.entry(for: FormID(0x20)) == nil)
        #expect(index.sortedKeys().isEmpty)
    }

    @Test func aFarReferenceInAnInteriorStandsThere() throws {
        try place()
        let adapter = RuntimeStateWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let places = ReferenceWhereabouts(game: host, core: adapter.core)
        #expect(places.standing(of: Self.far) == nil, "no script runtime places it")
        #expect(places.standing(of: .player) == nil, "no session")
        #expect(places.unloadedPlace(of: Self.far) == nil)
        let entry = try #require(host.fakeStreamer.pluginPlacementResult?.entry)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.placementResult = ReferencePlacement(
            state: ReferenceState(baseline: entry), location: .interior(FormID(1))
        )
        host.fakeScripts.bridge = bridge
        #expect(places.standing(of: Self.far)?.unloadedInterior == FormID(1))
        #expect(places.unloadedPlace(of: Self.far) == nil, "no plugin records")
        bridge.placementResult = ReferencePlacement(
            state: ReferenceState(baseline: entry), location: .exterior(CellCoordinate(x: 0, y: 0)),
            worldspace: "Nowhere"
        )
        #expect(places.standing(of: Self.far) == nil, "an unknown worldspace")
    }
}

extension UnloadedActorStatesTests {
    /// Outdoors the location list of the worldspace answers for the square of the reference.
    @Test func aFarReferenceOutdoorsIsInTheLocationOfItsSquare() throws {
        try place()
        let world = try ESMFile(data: CellSceneFixture().plugin())
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Base.esm", world)])
        )
        let town = LocationFixture.recordBytes(0x501, "Town", cellLists: [
            .init("LCEC", worldspace: 0x1A, cells: [CellCoordinate(x: 0, y: 0)])
        ])
        let locations = try ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("LCTN", contents: town)
        )
        host.sessionRecords = WorldStoresFixture.stores(
            pluginName: "Base.esm",
            locations: LocationStore(index: RecordIndex(
                plugins: [("Base.esm", locations)], recordTypes: ["LCTN"]
            ))
        )
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.placementResult = try ReferencePlacement(
            state: ReferenceState(
                baseline: #require(host.fakeStreamer.pluginPlacementResult?.entry)
            ),
            location: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Tamriel"
        )
        host.fakeScripts.bridge = bridge
        let adapter = RuntimeStateWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let place = try #require(
            ReferenceWhereabouts(game: host, core: adapter.core).unloadedPlace(of: Self.far)
        )
        #expect(place.worldspace == FormID(0x1A))
        #expect(place.location == ResolvedFormID(plugin: "Base.esm", objectID: 0x501))
    }

    @Test func theViewsOfTheWorldAreAddedToAnyContext() {
        host.fakeCrime.conditionResolutionResult = .empty
        var context = ConditionContext()
        RuntimeStateWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        ).addSeams(to: &context)
        _ = context[resolution: CrimeConditionResolution.self]
        #expect(host.fakeCrime.conditionResolutionCallCount == 1)
    }
}
