import Foundation
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldState
import simd

/// Where a dropped object lands.
nonisolated public struct DropPlacement: Equatable, Sendable {
    /// Cell the object comes to rest in. The caller supplies it because only
    /// the streamer knows which cell the player is standing in.
    public let location: CellSceneLocation
    /// The worldspace editor ID of an exterior cell. Nil for an interior.
    public let worldspace: String?
    public let position: SIMD3<Float>
    public let rotation: SIMD3<Float>
    /// The angle the drop fan keeps once this one lands, in radians. Nil for a drop that is
    /// not the player's.
    public var keptTurn: Float?

    public init(
        location: CellSceneLocation,
        worldspace: String? = nil,
        position: SIMD3<Float>,
        rotation: SIMD3<Float> = .zero
    ) {
        self.location = location
        self.worldspace = worldspace
        self.position = position
        self.rotation = rotation
    }
}
