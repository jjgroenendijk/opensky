// Which voices are turned down, and how long each change takes.

@testable import OpenSkyAudio
import Testing

struct VoiceMixTests {
    private typealias Voice = VoiceMix.Voice
    private static let down = VoiceMix.turnedDownGain

    private static func voice(
        _ id: Int, at distance: Float?, left: Double? = 10, partner: Bool = false
    ) -> Voice {
        Voice(id: id, distance: distance, secondsLeft: left, isDialoguePartner: partner)
    }

    private static func isClose(_ value: Float, _ expected: Float) -> Bool {
        abs(value - expected) < 1e-4
    }

    @Test func theTurnedDownGainIsTwelveDecibelsDown() {
        #expect(Self.isClose(Self.down * Self.down * Self.down * Self.down, 0.003_981))
    }

    @Test func aNearVoiceTurnsTheFarOnesDownInHalfASecond() {
        var mix = VoiceMix()
        let voices = [Self.voice(1, at: 250), Self.voice(2, at: 251)]
        voices.forEach { mix.start($0) }
        mix.advance(voices, seconds: 0.25)
        #expect(Self.isClose(mix.level(of: 2).gain, (1 + Self.down) / 2))
        mix.advance(voices, seconds: 0.25)
        #expect(Self.isClose(mix.level(of: 2).gain, Self.down))
        #expect(mix.level(of: 1).gain == 1)
        #expect(Self.isClose(mix.othersGain, Self.down))
    }

    @Test func farVoicesAloneKeepTheirFullLevel() {
        var mix = VoiceMix()
        mix.advance([Self.voice(1, at: 900), Self.voice(2, at: 400)], seconds: 5)
        #expect(mix.level(of: 1).gain == 1)
        #expect(mix.level(of: 2).gain == 1)
    }

    @Test func aFarVoiceThatStartsLateStartsTurnedDown() {
        var mix = VoiceMix()
        let near = Self.voice(1, at: 10)
        mix.advance([near], seconds: 1)
        mix.start(Self.voice(2, at: 900))
        #expect(Self.isClose(mix.level(of: 2).gain, Self.down))
    }

    /// The other voices come back while the last half second of the near one plays.
    @Test func aNearVoiceStopsHighlightingBeforeItEnds() {
        var mix = VoiceMix()
        let far = Self.voice(2, at: 900)
        mix.advance([Self.voice(1, at: 10), far], seconds: 1)
        mix.advance([Self.voice(1, at: 10), far], seconds: 1)
        mix.advance([Self.voice(1, at: 10, left: 0.5), far], seconds: 0.5)
        #expect(Self.isClose(mix.level(of: 2).gain, 1))
        #expect(mix.level(of: 1).gain == 1)
    }

    @Test func theDialoguePartnerIsInNoGroupAndMovesInOneSecond() {
        var mix = VoiceMix()
        let far = Self.voice(2, at: 900)
        mix.advance([Self.voice(1, at: 10, partner: true), far], seconds: 2)
        #expect(mix.level(of: 2).gain == 1)
        #expect(mix.level(of: 1).partnerShare == 1, "a new line of the partner does not fade")
        mix.advance([Self.voice(2, at: 900, partner: true)], seconds: 0.25)
        #expect(Self.isClose(mix.level(of: 2).partnerShare, 0.25))
        #expect(mix.level(of: 1) == .full, "a voice that ended is forgotten")
    }

    /// A talking object and a line in the player's head turn nothing down, and a near actor
    /// does not turn them down.
    @Test func aVoiceWithoutFeetIsNeitherNearNorFar() {
        var mix = VoiceMix()
        mix.advance([Self.voice(1, at: nil), Self.voice(2, at: 900)], seconds: 1)
        #expect(mix.level(of: 2).gain == 1)
        let voices = [Self.voice(1, at: nil), Self.voice(3, at: 10)]
        mix.advance(voices, seconds: 1)
        mix.advance(voices, seconds: 1)
        #expect(mix.level(of: 1).gain == 1)
        mix.advance(voices + [Self.voice(4, at: nil)], seconds: 0.1)
        #expect(mix.level(of: 4).gain == 1, "also one that starts late")
    }
}
