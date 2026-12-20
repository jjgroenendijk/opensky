// The game's grass wind strength (docs/skyrim/world/grass.md).

import OpenSkyRendering
import Testing

struct GrassWindStrengthTests {
    @Test func calmWeatherStillMovesGrass() {
        #expect(GrassRenderPolicy.windStrength(speed: 0) == 5)
    }

    @Test func aLightWindFollowsTheRule() {
        #expect(abs(GrassRenderPolicy.windStrength(speed: 0.1) - 17) < 1.0e-4)
    }

    @Test func aStormStopsAtSixty() {
        #expect(GrassRenderPolicy.windStrength(speed: 1) == 60)
    }
}
