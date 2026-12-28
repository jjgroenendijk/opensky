// The test before an NPC gets on its horse (docs/skyrim/world/npc-riding.md#the-test).

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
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
struct AIHorsesTests {
    private static let rider = PackageRuntimeFixture.key(0x20)
    private static let horse = PackageRuntimeFixture.key(0x21)

    private let host = AIHost()
    private let core = FakeVehicleCorePort()
    private let vehicles = FakeVehiclePort()
    private let adapter: AIWorldAdapter

    /// A rider whose record names the horse. Both stand on one spot of a cell.
    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        let record = ESMFixture.record(
            "ACHR", formID: 0x20,
            data: PackageRuntimeFixture.formIDField("NAME", 0x600)
                + ESMFixture.field("DATA", Data(count: 24))
                + PackageRuntimeFixture.formIDField("XHOR", 0x21)
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("ACHR", contents: record)
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", file)])
        )
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.formIDResolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        bridge.scriptedStateResult = ScriptedReferenceState()
        host.fakeScripts.bridge = bridge
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x900))
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .one)
        vehicles.core = core
        vehicles.seatResult = true
        host.fakeVehicleWorld.vehicles = vehicles
    }

    @Test func aFreeHorseCloseByIsMounted() {
        #expect(adapter.worlds.mountPackageActor(Self.rider) == Self.horse)
        #expect(vehicles.seatCalls.map(\.horse) == [Self.horse])
    }

    @Test func aHorseOfAnUnknownPlaceIsLeft() {
        host.fakeStreamer.cellLocationResult = nil
        #expect(adapter.worlds.mountPackageActor(Self.rider) == nil)
        #expect(vehicles.seatCalls.isEmpty)
    }

    @Test func aRiddenHorseIsLeft() {
        core.mounts = [PackageRuntimeFixture.key(0x22): Self.horse]
        #expect(adapter.worlds.mountPackageActor(Self.rider) == nil)
    }

    @Test func aDeadHorseIsLeft() {
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(adapter.worlds.mountPackageActor(Self.rider) == nil)
    }

    @Test func aDistanceOnlyCountsInOneSpace() {
        let tamriel = ActorWhereabouts(point: .zero, space: .worldspace("tamriel"))
        let city = ActorWhereabouts(point: SIMD3(0, 3, 4), space: .worldspace("city"))
        let keep = ActorWhereabouts(point: .zero, space: .interior(FormID(1)))
        let house = ActorWhereabouts(point: .zero, space: .interior(FormID(2)))
        #expect(tamriel.distance(to: city) { _, _ in true } == 5, "height counts")
        #expect(tamriel.distance(to: city) { _, _ in false } == nil)
        #expect(tamriel.distance(to: keep) { _, _ in true } == nil)
        #expect(keep.distance(to: house) { _, _ in true } == nil)
        #expect(keep.distance(to: keep) { _, _ in false } == 0)
    }
}
