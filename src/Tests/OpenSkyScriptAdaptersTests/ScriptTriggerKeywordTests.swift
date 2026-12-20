// A trigger volume whose activator names a keyword lets only an actor with that keyword
// set it off; one without a keyword lets everyone (docs/skyrim/physics/trigger-volumes.md).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ScriptTriggerKeywordTests {
    private let host = ScriptHost()
    private let adapter: ScriptWorldAdapter
    private let bridge = PapyrusWorldStateBridge(worldState: WorldStateStore())
    private static let volume = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x210)

    init() throws {
        adapter = ScriptWorldAdapter(game: host, stage: nil)
        let fixtures = try CellSceneFixture()
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("ACTI", contents: ESMFixture.recordBytes(
                    "ACTI", formID: 0x300, fields: [("KNAM", ESMFixture.u32(0x400))]
                ))
                + ESMFixture.topGroup("CELL", contents: fixtures.interiorCellGroup(
                    formID: 0x1234, refs: fixtures.refrRecord(formID: 0x210, base: 0x300)
                ))
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
    }

    @Test func aVolumeWithoutAKeywordSeesEveryone() {
        let event = TriggerTransitionEvent(reference: .generated(9), phase: .enter)
        #expect(ScriptWorldAdapter.TriggerKeywords(owner: adapter).sees(event))
    }

    @Test func aKeywordVolumeIgnoresAnActorItCannotCheck() {
        let event = TriggerTransitionEvent(reference: Self.volume, phase: .enter, actor: .player)
        #expect(!ScriptWorldAdapter.TriggerKeywords(owner: adapter).sees(event))
        adapter.state.bridge = bridge
        #expect(!ScriptWorldAdapter.TriggerKeywords(owner: adapter).sees(event))
    }
}
