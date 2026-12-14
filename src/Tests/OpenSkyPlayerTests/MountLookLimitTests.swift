// A rider's and a seated player's view pitch stays inside the game's look limits.

import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import Testing

struct MountLookLimitTests {
    private func degrees(_ radians: Float) -> Float {
        (radians * 180 / .pi * 1000).rounded() / 1000
    }

    @Test func eachMountHasItsOwnLookLimits() {
        let settings = MountSettings.vanilla
        let drawn = settings.lookPitchRange(on: .horse, weaponOut: true)
        let sheathed = settings.lookPitchRange(on: .horse, weaponOut: false)
        #expect(degrees(drawn.lowerBound) == -40 && degrees(drawn.upperBound) == 25)
        #expect(degrees(sheathed.lowerBound) == -90 && degrees(sheathed.upperBound) == 25)
        for weaponOut in [false, true] {
            let dragon = settings.lookPitchRange(on: .dragon, weaponOut: weaponOut)
            #expect(degrees(dragon.lowerBound) == -70 && degrees(dragon.upperBound) == 45)
        }
        #expect(degrees(settings.sittingMaximumLookDown) == 40)
    }

    @Test func theLimitsComeFromTheGame() throws {
        let store = try GameSettingFixture.store([
            "fFlyingMountedMaxLookingDown": .float(60), "fHorseMaxUpwardPitch": .float(30),
            "fSittingMaxLookingDown": .float(0)
        ])
        let settings = MountSettings.resolve(store: store)
        #expect(settings.flyingMaximumLookDownDegrees == 60)
        #expect(settings.horseMaximumUpwardPitchDegrees == 30)
        #expect(settings.sittingMaximumLookDownDegrees == 40, "0 keeps the vanilla value")
    }
}
