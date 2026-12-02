// How long a line said by a reference that is not an actor lasts
// (docs/engine/dialogue.md#speech-timers).

import Foundation
import OpenSkyDialogueInterface
import Testing

@MainActor
struct NonActorLineTests {
    @Test func aLineWithNoVoiceFileLastsTheSubtitleDelay() {
        var settings = SpeechTimerSettings.vanilla
        #expect(settings.nonActorLineSeconds(soundSeconds: nil) == 8)
        settings.subtitleSpeechDelay = 1.5
        #expect(settings.nonActorLineSeconds(soundSeconds: nil) == 1.5)
    }

    @Test func aVoicedLineLastsItsSoundPlusThePadding() {
        let settings = SpeechTimerSettings.vanilla
        #expect(settings.nonActorLineSeconds(soundSeconds: 3) == 3.5)
    }

    @Test func aLineOfNoLengthLastsTwoSeconds() {
        var settings = SpeechTimerSettings.vanilla
        settings.voiceFilePadding = 0
        #expect(settings.nonActorLineSeconds(soundSeconds: 0) == 2)
        #expect(settings.nonActorLineSeconds(soundSeconds: -1) == 2)
    }
}
