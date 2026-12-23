// `GetCurrentShoutVariation` for the player: it rises with the hold and stays after the
// spell until the graph's `IsShouting` ends.

import OpenSkyFormatsESM
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
import Testing

extension ShoutTests {
    @Test func theVariationRisesWithTheHold() throws {
        let trial = try session()
        let voice = trial.coordinator.shoutVoice
        #expect(voice.variation(of: .player) == nil)
        _ = voice.advanceShout(held: true, delta: 0.1, events: [], isPlayerControlled: true)
        #expect(voice.variation(of: .player) == 0)
        _ = voice.advanceShout(held: false, delta: 0.1, events: [], isPlayerControlled: true)
        #expect(voice.variation(of: .player) == 0)
    }

    @Test func theVariationLastsUntilTheGraphStopsShouting() throws {
        var trial = try session()
        _ = trial.shout(holding: 0.5)
        let voice = trial.coordinator.shoutVoice
        #expect(voice.variation(of: .player) == 1)
        _ = voice.advanceNPCShouts(delta: 1) { _ in true }
        #expect(voice.variation(of: .player) == 1)
        _ = voice.advanceNPCShouts(delta: 1) { _ in false }
        #expect(voice.variation(of: .player) == nil)
    }

    /// The vanilla timeout is 8 seconds from the start of the shout.
    @Test func aGraphThatNeverStopsLosesTheVariationAtTheTimeout() throws {
        var trial = try session()
        _ = trial.shout(holding: 0.5)
        let voice = trial.coordinator.shoutVoice
        _ = voice.advanceNPCShouts(delta: 7) { _ in true }
        #expect(voice.variation(of: .player) == 1)
        _ = voice.advanceNPCShouts(delta: 1) { _ in true }
        #expect(voice.variation(of: .player) == nil)
    }
}
