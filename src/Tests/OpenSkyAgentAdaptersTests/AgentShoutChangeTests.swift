import Foundation

// `debug shout` gives the player a shout's words and readies it, as the shout natives do.

@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct AgentShoutChangeTests {
    private let host = AgentHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let world: AgentWorldAdapter
    private let spell = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0xB8780)

    init() {
        host.fakeScripts.bridge = bridge
        bridge.localFormIDResult = FormID(0xB8780)
        world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
    }

    private func result(_ change: AgentWorldChange) throws -> [String: AgentJSON] {
        guard
            case let .done(.success(.object(fields))) = try world.perform(.world(change))
        else {
            Issue.record("no answer")
            return [:]
        }
        return fields
    }

    @Test func aShoutIsGivenWithItsFirstWordsAndReadied() throws {
        let store = try ShoutStore(index: RecordIndex(
            plugins: [("skyrim.esm", ShoutPluginFixture.plugin())],
            recordTypes: ["MGEF", "SPEL", "SHOU", "WOOP"]
        ))
        let shout = try #require(store.shouts.values.first)
        let shoutKey = ReferenceKey(resolved: shout.id)
        host.fakeMagic.shouts = [shoutKey: shout]
        bridge.referenceKeyResult = shoutKey
        bridge.localFormIDResult = FormID(ShoutPluginFixture.Form.shout)
        let answer = try result(.shout(shout: "C01", words: 1))
        #expect(bridge.updateScriptedStateCalls == [.player])
        #expect(answer["words"]?.arrayValue?.count == 1)
        bridge.referenceKeyResult = spell
        #expect(throws: AgentFailure.self) {
            try world.perform(.world(.shout(shout: "B8780", words: 3)))
        }
        let word = ReferenceKey.generated(9)
        var state = ScriptedReferenceState()
        state.setFlag(ScriptedStateName.shoutUnequipped, true)
        AgentChangesAdapter.grant(shoutKey, words: [word], to: &state)
        #expect(state.flag(ScriptedStateName.shout(shoutKey)) == true)
        #expect(state.flag(ScriptedStateName.wordUnlocked(word)) == true)
        #expect(state.form(ScriptedStateName.equippedShout) == shoutKey)
        #expect(state.flag(ScriptedStateName.shoutUnequipped) == nil)
    }
}
