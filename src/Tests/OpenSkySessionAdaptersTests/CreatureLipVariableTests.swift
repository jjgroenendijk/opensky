// The audio adapter reads a race's lip targets and sets them on the actor's graph.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkySessionAdapters
import OpenSkySessionTesting
import Testing

@MainActor
struct CreatureLipVariableTests {
    private let host = SessionHost()
    private static let dragon = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)

    @Test func theNamesAreTheRacesTargetsInRecordOrder() throws {
        let adapter = AudioWorldAdapter(game: host)
        #expect(adapter.lipVariableNames(of: Self.dragon).isEmpty)
        host.fakeEffectsWorld.raceResult = try Self.race(flags: 0)
        #expect(adapter.lipVariableNames(of: Self.dragon) == ["LipBigAah", "LipDST"])
    }

    /// A race with the FaceGen Head flag moves its face instead.
    @Test func aFaceGenRaceNamesNoVariables() throws {
        host.fakeEffectsWorld.raceResult = try Self.race(flags: Race.Flags.faceGenHead.rawValue)
        #expect(AudioWorldAdapter(game: host).lipVariableNames(of: Self.dragon).isEmpty)
    }

    private static func race(flags: UInt32) throws -> Race {
        let names = ["LipBigAah", "LipDST"].reduce(Data()) {
            $0 + ESMFixture.field("PHTN", ESMFixture.zstring($1))
        }
        let data = Data(count: 32) + ESMFixture.u32(flags)
        return try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x12E82, data: ESMFixture.field("DATA", data) + names
            )),
            localized: false
        )
    }

    @Test func theValuesGoToTheActorsGraph() {
        let graphs = FakeActorGraphPort()
        host.fakeActorGraphWorld.graphs = graphs
        AudioWorldAdapter(game: host).setLipVariables(
            ["LipDST": 0.5, "LipBigAah": 0.25], of: Self.dragon
        )
        #expect(graphs.setVariableCalls.map(\.name) == ["LipBigAah", "LipDST"])
        #expect(graphs.setVariableCalls.map(\.value) == [.real(0.25), .real(0.5)])
        #expect(graphs.setVariableCalls.allSatisfy { $0.actor == Self.dragon })
    }
}
