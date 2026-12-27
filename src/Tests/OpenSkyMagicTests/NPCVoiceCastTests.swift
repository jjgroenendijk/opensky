// An NPC's voice cast speaks its lines and releases at 0.2 s and 0.9 s by the word count,
// once the graph raised BeginCastVoice. The word's spell fires on the graph's event only,
// and the cast ends when IsShouting is false or after the 8 s timeout.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyMagic
import Testing

struct NPCVoiceCastTests {
    private static let spell = ReferenceKey.generated(9)

    private static func run(
        words: Int, beginsAt: Float = 0, heardAt: Float? = nil, shoutingUntil: Float = 0,
        breathesUntil: Float = 0, seconds: Float = 2
    ) -> [(Float, NPCVoiceStep)] {
        var cast = NPCVoiceCast(spell: spell, words: words)
        var steps: [(Float, NPCVoiceStep)] = []
        for frame in 1 ... Int(seconds * 60) {
            let time = Float(frame) / 60
            let news = VoiceGraphNews(
                began: time >= beginsAt, fired: heardAt.map { time >= $0 } ?? false
            )
            let next = cast.advance(
                delta: 1 / 60, news: news, isVoiceBusy: time < max(shoutingUntil, breathesUntil),
                settings: ShoutSettings()
            )
            steps += next.map { (time, $0) }
            if next.contains(.end) {
                break
            }
        }
        return steps
    }

    @Test func threeWordsSpeakTheLongLinesThenFire() {
        let steps = Self.run(words: 3, heardAt: 1.2)
        #expect(steps.map(\.1) == [
            .line(.startLong), .line(.endLong), .release, .fire, .end
        ])
        #expect(abs(steps[0].0 - 0.2) < 0.02)
        #expect(abs(steps[1].0 - 0.9) < 0.02)
        #expect(abs(steps[2].0 - 0.9) < 0.02)
        #expect(abs(steps[3].0 - 1.2) < 0.02)
    }

    @Test func twoWordsEndShort() {
        #expect(Self.run(words: 2, heardAt: 1).map(\.1) == [
            .line(.startLong), .line(.endShort), .release, .fire, .end
        ])
    }

    @Test func oneWordSpeaksOnlyTheShortStart() {
        #expect(Self.run(words: 1, heardAt: 0.5).map(\.1) == [
            .line(.startShort), .release, .fire, .end
        ])
    }

    /// A graph that never raises the spell event loses the spell at the timeout.
    @Test func withoutTheGraphEventNoSpellFires() {
        #expect(Self.run(words: 1, seconds: 10).map(\.1) == [.line(.startShort), .release, .end])
    }

    /// The clock runs from the request, so a late start releases at once.
    @Test func aLateStartReleasesAtOnce() throws {
        #expect(Self.run(words: 3, beginsAt: 20, seconds: 5).isEmpty)
        let steps = Self.run(words: 3, beginsAt: 1.5, heardAt: 1.6)
        let release = try #require(steps.first { $0.1 == .release })
        #expect(abs(release.0 - 1.5) < 0.02)
        #expect(steps.map(\.1).prefix(3) == [.line(.startLong), .line(.endLong), .release])
    }

    @Test func aSpellEventBeforeTheReleaseEndsTheCast() {
        #expect(Self.run(words: 3, heardAt: 0.5).map(\.1) == [.line(.startLong), .end])
    }

    @Test func aBreathKeepsTheCast() throws {
        let steps = Self.run(words: 1, heardAt: 0.5, breathesUntil: 1.2)
        let end = try #require(steps.first { $0.1 == .end })
        #expect(abs(end.0 - 1.2) < 0.02)
    }

    /// The cast ends on the first update after the spell where `IsShouting` is false.
    @Test func theCastLastsWhileTheGraphIsShouting() throws {
        let steps = Self.run(words: 1, heardAt: 0.5, shoutingUntil: 1.5)
        let end = try #require(steps.first { $0.1 == .end })
        #expect(abs(end.0 - 1.5) < 0.02)
    }

    /// A graph that stays in the shout is cancelled 8 s after the request.
    @Test func theTimeoutEndsTheCast() throws {
        let steps = Self.run(words: 1, heardAt: 0.5, shoutingUntil: 20, seconds: 10)
        let end = try #require(steps.first { $0.1 == .end })
        #expect(abs(end.0 - ShoutSettings().timeout) < 0.02)
    }

    @Test func theLinesUseTheVoicePowerTopics() {
        #expect(VoicePowerLine.startShort.subtype == "VPSS")
        #expect(VoicePowerLine.startLong.subtype == "VPSL")
        #expect(VoicePowerLine.endShort.subtype == "VPES")
        #expect(VoicePowerLine.endLong.subtype == "VPEL")
    }
}
