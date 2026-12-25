// `StartSneaking` toggles the player's sneak, and the stance of a conscious NPC.

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeSneakTests {
    @Test func startSneakingTogglesThePlayerAndAConsciousActor() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        var toggles = 0
        fixture.session.bridge.natives.player.togglePlayerSneaking = { toggles += 1 }
        var actors: [ReferenceKey] = []
        fixture.session.bridge.gameNatives.toggleActorSneak = { actors.append($0) }
        let sneak = { (receiver: PapyrusObjectHandle?) in
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", "StartSneaking", receiver: receiver
            ))
        }
        #expect(sneak(fixture.receiver) == .returned(.none))
        #expect(toggles == 0)
        #expect(actors.count == 1)
        let actor = try #require(actors.first)
        fixture.session.bridge.updateScriptedState(of: actor) {
            $0.setFlag(ScriptedStateName.unconscious, true)
        }
        #expect(sneak(fixture.receiver) == .returned(.none))
        #expect(actors.count == 1)
        let player = try #require(fixture.session.bridge.objectHandle(for: .player))
        #expect(sneak(player) == .returned(.none))
        #expect(toggles == 1)
    }
}
