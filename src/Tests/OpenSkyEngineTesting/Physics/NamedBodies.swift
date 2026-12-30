// Physics values for adapter tests, which do not import the physics module themselves.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable public import OpenSkyPhysics
import simd

public enum NamedBodies {
    public static let standingCapsule = PlayerCapsule.standard
    public static let dangerousMark = ActorWaterMark(isWet: true, isDangerousCell: true)

    /// Water with its surface at 0, in a cell whose water hurts.
    public static var dangerousWater: WaterReading {
        var reading = WaterReading(surface: 0)
        reading.isDangerousCell = true
        return reading
    }

    /// A trigger box that is not turned.
    public static func triggerBox(
        _ reference: ReferenceKey, at center: SIMD3<Float>, halfExtents: SIMD3<Float>
    ) -> TriggerVolume {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4(center, 1)
        return TriggerVolume(
            reference: reference, formID: FormID(1), transform: transform,
            geometry: .box(halfExtents: halfExtents),
            bounds: ModelBounds(min: center - halfExtents, max: center + halfExtents)
        )
    }
}
