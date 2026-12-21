// The interior or worldspace a reference stands in, and how two of them compare.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import Testing

struct SceneSpaceTests {
    @Test func anExteriorIsItsWorldspaceAndAnInteriorItsCell() {
        let field = CellSceneLocation.exterior(CellCoordinate(x: 1, y: 2))
        #expect(SceneSpace(location: field, worldspace: "Tamriel") == .worldspace("tamriel"))
        #expect(SceneSpace(location: field, worldspace: nil) == nil)
        #expect(SceneSpace(location: nil, worldspace: "Tamriel") == nil)
        #expect(SceneSpace(location: .interior(FormID(0x40)), worldspace: "Tamriel")
            == .interior(FormID(0x40)))
    }

    @Test func onlyTwoKnownPlacesCanDiffer() {
        #expect(SceneSpace.match(.interior(FormID(1)), .interior(FormID(1))))
        #expect(!SceneSpace.match(.interior(FormID(1)), .interior(FormID(2))))
        #expect(!SceneSpace.match(.interior(FormID(1)), .worldspace("tamriel")))
        #expect(SceneSpace.match(nil, .worldspace("tamriel")))
    }
}
