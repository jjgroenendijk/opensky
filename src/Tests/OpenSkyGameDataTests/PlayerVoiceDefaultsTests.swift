// The player's voice type comes from the Default Objects, by sex.

import OpenSkyFormatsESM
import OpenSkyGameData
import Testing

struct PlayerVoiceDefaultsTests {
    @Test func theVoiceFollowsThePlayersSex() {
        let voices = PlayerVoiceDefaults(male: FormID(0x13AD1), female: FormID(0x13AD2))
        #expect(voices.voiceType(isFemale: false) == FormID(0x13AD1))
        #expect(voices.voiceType(isFemale: true) == FormID(0x13AD2))
        #expect(PlayerVoiceDefaults().voiceType(isFemale: true) == nil)
    }
}
