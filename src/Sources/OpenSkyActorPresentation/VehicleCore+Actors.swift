// Which linked references are actors, and how they are drawn: heading first, then the
// actor's own tilt (docs/skyrim/actors/actor-tilt.md).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

nonisolated extension VehicleCore {
    /// A rider and a horse that carries or tows are actors, drawn heading first
    /// (docs/skyrim/actors/actor-tilt.md#how-the-tilt-is-drawn). A cart is not.
    public func isActor(_ key: ReferenceKey) -> Bool {
        if let link = links[key] {
            switch link.seat {
            case .towed: return false
            case .fixed, .bone, .clip: return true
            }
        }
        return links.values.contains { link in
            guard link.carrier == key else { return false }
            switch link.seat {
            case .fixed: return false
            case .towed, .bone, .clip: return true
            }
        }
    }

    /// `pose` as a matrix, in the order the reference is drawn in.
    public func matrix(of key: ReferenceKey, _ pose: ReferenceTransformOverride) -> float4x4 {
        isActor(key)
            ? MatrixMath.actorPlacement(position: pose.position, rotation: pose.rotation, scale: 1)
            : Self.matrix(pose)
    }

    func transform(of key: ReferenceKey, _ matrix: float4x4) -> ReferenceTransformOverride {
        guard isActor(key) else { return Self.transform(matrix) }
        return ReferenceTransformOverride(
            position: SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z),
            rotation: MatrixMath.actorAngles(of: simd_quatf(Self.rotation(of: matrix)))
        )
    }

    /// A rider on a saddle bone. The player's body takes the mount's tilt; an NPC rider keeps
    /// its own, which is level, and takes only the mount's heading
    /// (docs/skyrim/actors/actor-tilt.md#riders-and-passengers).
    static func saddled(_ rider: ReferenceKey, carrier: float4x4, bone: SIMD3<Float>) -> float4x4 {
        let seat = carrier * MatrixMath.translation(bone)
        guard rider != .player else { return seat }
        let heading = MatrixMath.actorAngles(of: simd_quatf(rotation(of: carrier))).z
        return MatrixMath.translation(SIMD3(seat.columns.3.x, seat.columns.3.y, seat.columns.3.z))
            * MatrixMath.rotationZ(radians: -heading)
    }

    static func rotation(of matrix: float4x4) -> float3x3 {
        float3x3(
            SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z),
            SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z),
            SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z)
        )
    }
}
