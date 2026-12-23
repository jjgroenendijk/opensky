// `debug combatstyle` sets the combat style of one placed actor, and removes it.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct AgentCombatStyleTests {
    private let host = AgentHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let world: AgentWorldAdapter
    private let style = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0xB8780)

    init() {
        host.fakeScripts.bridge = bridge
        bridge.referenceKeyResult = style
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

    @Test func aCombatStyleIsSetOnOneActorAndRemoved() throws {
        host.fakeWorldState.componentResult = ReferenceCombatStyle(style: style)
        let answer = try result(.combatStyle(reference: "B8780", style: "B8780"))
        #expect(bridge.writeCalls.map(\.key) == [style])
        #expect(answer["style"] == .formID(0xB8780))
        host.fakeWorldState.componentResult = nil
        let removed = try result(.combatStyle(reference: "B8780", style: nil))
        #expect(bridge.writeCalls.count == 1)
        #expect(host.fakeWorldState.resetKindForCalls.map(\.kind) == [.combatStyle])
        #expect(removed["style"] == .null)
    }
}
