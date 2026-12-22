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
        let fields = ["LipBigAah", "LipDST"].reduce(Data()) {
            $0 + ESMFixture.field("PHTN", ESMFixture.zstring($1))
        }
        host.fakeEffectsWorld.raceResult = try Race(
            record: ESMFixture.parseRecord(
                ESMFixture.record("RACE", formID: 0x12E82, data: fields)
            ),
            localized: false
        )
        #expect(adapter.lipVariableNames(of: Self.dragon) == ["LipBigAah", "LipDST"])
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
