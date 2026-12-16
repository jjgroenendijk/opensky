// The three sky modes and what picks them (docs/engine/sky-modes.md).

@testable import OpenSkyCells
import OpenSkyFormatsESM
import Testing

struct CellSkyModeTests {
    private typealias World = CellSkyMode.WorldSky

    @Test func anInteriorShowsTheSkyOnlyWithItsFlag() {
        let both: Cell.Flags = [.showSky, .useSkyLighting]
        #expect(CellSkyMode.interior([]) == .none)
        #expect(CellSkyMode.interior(.useSkyLighting) == .none, "sky lighting alone does nothing")
        #expect(CellSkyMode.interior(.showSky) == .dome)
        #expect(CellSkyMode.interior(both) == .full)
        #expect(CellSkyMode.interior(both, in: World(hasLightingTemplate: true)) == .dome)
    }

    @Test func aWorldWithALightingTemplateDrawsTheDome() {
        #expect(CellSkyMode.exterior(in: World()) == .full)
        #expect(
            CellSkyMode.exterior(in: World(hidesSky: true)) == .full,
            "no sky without a template"
        )
        #expect(CellSkyMode.exterior(in: World(hasLightingTemplate: true)) == .dome)
        #expect(CellSkyMode.exterior(in: World(hasLightingTemplate: true, hidesSky: true)) == .none)
    }
}
