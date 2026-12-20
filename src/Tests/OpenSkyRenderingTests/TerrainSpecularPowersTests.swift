// The LTEX SNAM powers a terrain quadrant gives the land shader (docs/skyrim/formats/land.md#ltex).

import OpenSkyRendering
import Testing

struct TerrainSpecularPowersTests {
    /// Six slots: the base and five layers; a later layer and a missing one take 30.
    @Test func layersPastTheFifthTakeTheDefault() {
        let powers = TerrainSpecularPowers(base: 12, layers: [1, 2, 3, 4, 5, 6, 7])
        #expect(powers.base == 12)
        #expect(powers.layers == SIMD8(1, 2, 3, 4, 5, 30, 30, 30))
        #expect(TerrainSpecularPowers().base == 30)
    }
}
