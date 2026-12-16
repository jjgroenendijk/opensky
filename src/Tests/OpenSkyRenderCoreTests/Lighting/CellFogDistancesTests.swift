// The game's fog clamp for cell and lighting template fog
// (docs/engine/sky-modes.md#fog-distances).

@testable import OpenSkyRenderCore
import Testing

struct CellFogDistancesTests {
    @Test func aMissingNearIsSeventeenPercentOfTheFar() {
        let fog = FogParameters.cellDistances(near: 0, far: 5000)
        #expect(fog.near == 850)
        #expect(fog.far == 5000)
        #expect(FogParameters.cellDistances(near: 6000, far: 5000).near == 850)
        #expect(FogParameters.cellDistances(near: 5000, far: 5000).near == 5000)
    }

    @Test func aFarOutOfRangeIsTheFarthest() {
        #expect(FogParameters.cellDistances(near: 100, far: 0).far == 163_840)
        #expect(FogParameters.cellDistances(near: 100, far: 200_000).far == 163_840)
        #expect(FogParameters.cellDistances(near: -1, far: -1).near == 163_840 * 0.17)
        #expect(FogParameters.cellDistances(near: .nan, far: 5000).near.isNaN)
    }
}
