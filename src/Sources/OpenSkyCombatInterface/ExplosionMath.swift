import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
public import simd

/// One debris copy. A physics piece with a body falls and tumbles, and fades out at the end;
/// any other piece stays where it spawned. See docs/skyrim/formats/explosions.md#debr.
nonisolated public struct DebrisPiece: Sendable {
    public let path: String
    public private(set) var position: SIMD3<Float>
    public private(set) var rotation: simd_quatf
    public let scale: Float
    public let isPhysics: Bool
    public var age: Float = 0
    public let lifetime: Float
    /// Seconds a physics piece fades out over at the end of its life.
    public let fadeSeconds: Float
    /// The moving body of the piece's model; nil where nothing in the model can move.
    public private(set) var body: DynamicBody?
    private var carriedTime: Float = 0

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
        lifetime: Float,
        fadeSeconds: Float
    ) {
        self.path = path
        self.position = position
        self.rotation = rotation
        self.scale = scale
        self.isPhysics = isPhysics
        self.lifetime = lifetime
        self.fadeSeconds = fadeSeconds
    }

    /// Gives the piece the body its model describes, at rest where the piece is.
    public mutating func give(_ definition: DynamicBodyDefinition) {
        body = DynamicBody(
            key: .generated(0), reference: FormID(0), cell: .exterior(CellCoordinate(x: 0, y: 0)),
            definition: definition, originPosition: position, orientation: rotation
        )
    }

    /// Ages the piece, and moves it with its body in `world`.
    public mutating func advance(by seconds: Float, world: DynamicStepWorld?) {
        age += seconds
        guard let world, body?.isSleeping == false else { return }
        body?.advance(by: seconds, carry: &carriedTime, world: world)
        guard let body else { return }
        position = body.originPosition
        rotation = body.orientation
    }
}
