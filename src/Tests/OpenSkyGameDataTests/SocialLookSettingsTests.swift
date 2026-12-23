// The default look target's timing and distances, read from the game settings.

import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct SocialLookSettingsTests {
    @Test func theLookSettingsComeFromTheGame() throws {
        let store = try GameSettingFixture.store([
            "fUpdateDelaySecondsMin": .float(2), "fAIHoldDefaultHeadTrackTimer": .float(9),
            "fAIMaxHeadTrackDistance": .float(250), "fAIMaxHeadTrackDistanceFromPC": .float(900),
            "fAIMaxLargeCreatureHeadTrackDistance": .float(5000)
        ])
        let settings = SocialSettings.resolve(store: store)
        #expect(settings.lookCheckMin == 1, "an INI name in a plugin changes nothing")
        #expect(settings.lookHoldSeconds == 9)
        #expect(settings.lookDistance == 250 && settings.lookPlayerDistance == 900)
        #expect(settings.largeCreatureLookDistance == 5000)
    }

    @Test func missingLookSettingsKeepTheGameDefaults() throws {
        let settings = try SocialSettings.resolve(store: GameSettingFixture.store([:]))
        #expect(settings.lookCheckMin == 1 && settings.lookCheckMax == 1.5)
        #expect(settings.lookHoldSeconds == 5 && settings.lookChecksPerPass == 10)
        #expect(settings.lookDistance == 400 && settings.lookPlayerDistance == 2000)
        #expect(settings.largeCreatureLookDistance == 12000)
    }
}
