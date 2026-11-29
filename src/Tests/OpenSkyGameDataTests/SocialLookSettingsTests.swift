// The default look target's timing and distances, read from the game settings.

import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct SocialLookSettingsTests {
    @Test func theLookSettingsComeFromTheGame() throws {
        let store = try GameSettingFixture.store([
            "fUpdateDelaySecondsMin": .float(2), "fUpdateDelaySecondsMax": .float(1),
            "fAIHoldDefaultHeadTrackTimer": .float(9), "iUpdateActorsPerFrame": .integer(3),
            "fAIMaxHeadTrackDistance": .float(250), "fAIMaxHeadTrackDistanceFromPC": .float(900),
            "fAIMaxLargeCreatureHeadTrackDistance": .float(5000)
        ])
        let settings = SocialSettings.resolve(store: store)
        #expect(settings.lookCheckMin == 2)
        #expect(settings.lookCheckMax == 2, "the largest time is never below the smallest")
        #expect(settings.lookHoldSeconds == 9)
        #expect(settings.lookChecksPerPass == 3)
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
