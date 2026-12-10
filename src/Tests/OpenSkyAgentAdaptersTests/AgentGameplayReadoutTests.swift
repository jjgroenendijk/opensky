// The state reads show the last pain reactions, the burning torch, and an NPC's voice cast.

@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct AgentGameplayReadoutTests {
    private let host = AgentHost()
    private static let dragon = ReferenceKey.generated(7)

    private var readout: AgentGameplayReadout {
        AgentGameplayReadout(game: host)
    }

    @Test func painListsEachReactionWithItsCause() {
        host.fakeCombat.painReactions = [
            PainReaction(actor: .player, cause: .hardLanding, settings: .vanilla)
        ]
        #expect(readout.painState() == .array([
            ["actor": .string("\(ReferenceKey.player)"), "cause": "hardLanding"]
        ]))
    }

    @Test func aTorchInHandShowsItsTimeLeft() {
        #expect(readout.torchState() == .null)
        var burn = TorchBurn()
        _ = burn.advance(held: (FormID(0x1D4EC), 240), delta: 40)
        host.fakeInventory.torchBurnValue = burn
        #expect(readout.torchState()["secondsLeft"]?.doubleValue == 200)
    }

    @Test func aVoiceCastShowsItsWordsAndRecovery() {
        let voice = FakeMagicShoutVoicePort()
        host.fakeMagic.shoutVoice = voice
        #expect(readout.voiceState(of: Self.dragon) == .null)
        voice.npcVoiceCastResult = NPCVoiceCastReadout(
            spell: nil, words: 2, seconds: 0.5, recoverySeconds: 45
        )
        voice.npcVoiceCastResult?.lines = ["VoicePowerStartLong", "VoicePowerEndLong"]
        let state = readout.voiceState(of: Self.dragon)
        #expect(state["words"]?.doubleValue == 2)
        #expect(state["recovery"]?.doubleValue == 45)
        #expect(state["spell"] == .null)
        #expect(state["lines"] == .array(["VoicePowerStartLong", "VoicePowerEndLong"]))
    }
}
