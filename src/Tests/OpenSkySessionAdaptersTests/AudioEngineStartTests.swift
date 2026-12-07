// Once audio runs, the session reads its rumble and mix from the adapter, and a footstep
// impact shows its effect on the ground.

import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import Testing

@MainActor
struct AudioEngineStartTests {
    private let host = SessionHost()

    @Test func theSessionRumbleFollowsTheLouderSource() throws {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let audio = AudioWorldAdapter(game: host, stage: nil)
        AudioWorldAdapter.EngineStart.wire(audio)
        session.audio.controllerShakeMotors = SoundRumble(small: 0.5, big: 0.1)
        session.audio.soundRumble?(SoundRumble(small: 0.2, big: 0.4))
        let rumble = try #require(host.fakeControllerRumble.followCalls.first)
        #expect(rumble.small >= 0.5)
        #expect(rumble.big >= 0.1)
        let inputs = try #require(session.audio.soundMixInputs?())
        #expect(!inputs.dialogue)
    }

    @Test func aFootstepImpactShowsOnTheGround() throws {
        let audio = AudioWorldAdapter(game: host, stage: nil)
        let impact = try Impact(record: ESMFixture.record("IPCT", formID: 0x10, fields: [
            ("EDID", ESMFixture.zstring("FootstepImpact"))
        ]))
        AudioWorldAdapter.EngineStart.impacts(audio)(impact, SIMD3(1, 2, 3))
        #expect(host.fakeEffects.showImpactCalls.count == 1)
    }
}
