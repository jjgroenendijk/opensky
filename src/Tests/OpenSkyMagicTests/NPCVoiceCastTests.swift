// An NPC's voice cast speaks its lines at 0.2 s and 0.9 s by the word count, and fires the
// word's spell on the graph's event, or at the fallback time without one.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyMagic
import Testing

struct NPCVoiceCastTests {
    private static let spell = ReferenceKey.generated(9)

    private static func run(words: Int, heardAt: Float? = nil) -> [(Float, NPCVoiceStep)] {
        var cast = NPCVoiceCast(spell: spell, words: words)
        var steps: [(Float, NPCVoiceStep)] = []
        for frame in 1 ... 120 {
            let time = Float(frame) / 60
            let heard = heardAt.map { time >= $0 } ?? false
            for step in cast.advance(delta: 1 / 60, heardFire: heard, settings: ShoutSettings()) {
                steps.append((time, step))
            }
        }
        return steps
    }

    @Test func threeWordsSpeakTheLongLinesThenFire() {
        let steps = Self.run(words: 3, heardAt: 1.2)
        #expect(steps.map(\.1) == [.line(.startLong), .line(.endLong), .fire])
        #expect(abs(steps[0].0 - 0.2) < 0.02)
        #expect(abs(steps[1].0 - 0.9) < 0.02)
        #expect(abs(steps[2].0 - 1.2) < 0.02)
    }

    @Test func twoWordsEndShort() {
        #expect(Self.run(words: 2, heardAt: 1).map(\.1) == [
            .line(.startLong), .line(.endShort), .fire
        ])
    }

    @Test func oneWordSpeaksOnlyTheShortStart() {
        #expect(Self.run(words: 1, heardAt: 0.5).map(\.1) == [.line(.startShort), .fire])
    }

    @Test func withoutTheGraphEventTheSpellFiresAtTheFallbackTime() throws {
        let steps = Self.run(words: 1)
        let fire = try #require(steps.first { $0.1 == .fire })
        #expect(abs(fire.0 - ShoutSettings().fireWithoutGraphAfter) < 0.02)
        #expect(steps.filter { $0.1 == .fire }.count == 1)
    }

    @Test func theLinesUseTheVoicePowerTopics() {
        #expect(VoicePowerLine.startShort.subtype == "VPSS")
        #expect(VoicePowerLine.startLong.subtype == "VPSL")
        #expect(VoicePowerLine.endShort.subtype == "VPES")
        #expect(VoicePowerLine.endLong.subtype == "VPEL")
    }
}
