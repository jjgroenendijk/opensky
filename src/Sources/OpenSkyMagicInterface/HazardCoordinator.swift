import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics

/// A placed hazard as a cell build hands it over.
nonisolated public struct HazardPlacement: Equatable, Sendable {
    public let id: ReferenceKey
    public let spec: HazardSpec
    public let position: SIMD3<Float>
    /// What a spell launch passes; nil takes the `HAZD` values.
    public var launch: HazardLaunch?
    /// The cause of the explosion that placed it, who then casts its spell.
    public var creator: ReferenceKey?
    /// The placed reference's `XSCL`, which sizes the model only.
    public var scale: Float = 1

    public init(
        id: ReferenceKey, spec: HazardSpec, position: SIMD3<Float>, launch: HazardLaunch? = nil
    ) {
        self.id = id
        self.spec = spec
        self.position = position
        self.launch = launch
    }
}
