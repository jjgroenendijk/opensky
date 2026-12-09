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

    public init(
        id: ReferenceKey, spec: HazardSpec, position: SIMD3<Float>, launch: HazardLaunch? = nil
    ) {
        self.id = id
        self.spec = spec
        self.position = position
        self.launch = launch
    }
}
