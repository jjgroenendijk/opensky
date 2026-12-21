// The graph events that switch an actor's front/back tilt.

import OpenSkyWorldInterface
import Testing

struct CharacterPitchEventsTests {
    @Test func theTwoEventsSwitchThePitchAndOthersDoNot() {
        #expect(CharacterPitchEvents.pitchEnabled(by: "EnableCharacterPitch") == true)
        #expect(CharacterPitchEvents.pitchEnabled(by: "disablecharacterpitch") == false)
        #expect(CharacterPitchEvents.pitchEnabled(by: "FootLeft") == nil)
    }
}
