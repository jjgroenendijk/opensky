// A door with one box body, for the tests of the navmesh cut.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyPhysics
public import OpenSkyWorldInterface
public import simd

nonisolated extension NavigationDoorObstacle {
    public init(
        door: FormID, bounds: ObjectBounds, transform: simd_float4x4, isMinimalUse: Bool
    ) {
        self.init(
            door: door,
            pieces: [NavigationObstaclePiece(
                reference: door,
                bounds: ModelBounds(
                    min: SIMD3<Float>(bounds.minimum), max: SIMD3<Float>(bounds.maximum)
                ),
                transform: transform
            )],
            isMinimalUse: isMinimalUse
        )
    }
}
