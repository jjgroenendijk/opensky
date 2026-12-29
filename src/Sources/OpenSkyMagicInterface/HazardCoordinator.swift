import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
public import simd

/// A placed hazard as a cell build hands it over.
nonisolated public struct HazardPlacement: Equatable, Sendable {
    public let id: ReferenceKey
    public let spec: HazardSpec
    public var position: SIMD3<Float>
    /// What a spell launch passes; nil takes the `HAZD` values.
    public var launch: HazardLaunch?
    /// The cause of the explosion that placed it, who then casts its spell.
    public var creator: ReferenceKey?
    /// The placed reference's `XSCL`, which sizes the model only.
    public var scale: Float = 1
    /// The placed reference's turn.
    public var rotation = matrix_identity_float3x3
    /// The ground a guide trail lays it on; a launch brings its own.
    public var surface: HazardSurface?
    /// The guide effect that lays it; a launch brings its own.
    public var maker: HazardMaker?

    public init(
        id: ReferenceKey, spec: HazardSpec, position: SIMD3<Float>, launch: HazardLaunch? = nil
    ) {
        self.id = id
        self.spec = spec
        self.position = position
        self.launch = launch
    }
}
