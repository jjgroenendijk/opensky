import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import simd

/// One debris copy. A physics piece falls to the ground below it and fades out at the
/// end; a particle piece stays where it spawned. See docs/skyrim/formats/explosions.md#debr.
nonisolated public struct DebrisPiece: Equatable, Sendable {
    public let path: String
    public var position: SIMD3<Float>
    public var velocity: SIMD3<Float> = .zero
    public let rotation: simd_quatf
    public let scale: Float
    public let isPhysics: Bool
    /// The ground height a physics piece stops at, or nil when nothing is below it.
    public let floor: Float?
    public var age: Float = 0
    public let lifetime: Float
    /// Seconds a physics piece fades out over at the end of its life.
    public let fadeSeconds: Float

    public var isExpired: Bool {
        age >= lifetime
    }

    /// 1 while it shows fully, falling to 0 over the fade at the end of its life.
    public var opacity: Float {
        guard fadeSeconds > 0 else { return 1 }
        return min(max((lifetime - age) / fadeSeconds, 0), 1)
    }

    /// The model matrix: scaled, turned to face its direction, then placed.
    public var transform: float4x4 {
        var matrix = float4x4(rotation) * float4x4(diagonal: SIMD4(scale, scale, scale, 1))
        matrix.columns.3 = SIMD4(position, 1)
        return matrix
    }

    public init(
        path: String,
        position: SIMD3<Float>,
        rotation: simd_quatf,
        scale: Float,
        isPhysics: Bool,
        floor: Float?,
        lifetime: Float,
        fadeSeconds: Float
    ) {
        self.path = path
        self.position = position
        self.rotation = rotation
        self.scale = scale
        self.isPhysics = isPhysics
        self.floor = floor
        self.lifetime = lifetime
        self.fadeSeconds = fadeSeconds
    }
}
