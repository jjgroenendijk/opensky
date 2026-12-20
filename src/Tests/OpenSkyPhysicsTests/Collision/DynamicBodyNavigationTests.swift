// A loose body of an obstacle reference carries its navmesh-cutting pieces with it
// (docs/skyrim/formats/navmesh.md#obstacle-references).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import simd
import Testing

struct DynamicBodyNavigationTests {
    @Test func aLooseBodyPosesItsPiecesFromItsOrigin() {
        let turn = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1))
        var body = DynamicBodyScene.cube(
            key: .generated(1),
            center: SIMD3(100, 0, 0),
            orientation: turn
        )
        var definition = body.definition
        definition.navigationPieces = [NavigationObstaclePiece(
            reference: FormID(0xB00),
            bounds: ModelBounds(min: .zero, max: SIMD3(1, 1, 1)),
            transform: MatrixMath.translation(SIMD3(10, 0, 0))
        )]
        body = DynamicBody(
            key: body.key, reference: body.reference, cell: body.placingCell,
            definition: definition, originPosition: SIMD3(100, 0, 0), orientation: turn
        )
        let posed = body.posedNavigationPieces
        #expect(posed.count == 1)
        let origin = posed[0].transform.columns.3
        #expect(simd_distance(SIMD3(origin.x, origin.y, origin.z), SIMD3(100, 10, 0)) < 1e-4)
    }
}
