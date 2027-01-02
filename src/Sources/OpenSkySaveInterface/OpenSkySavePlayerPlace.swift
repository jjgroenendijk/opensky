import Foundation
import OpenSkyFormatsCore
public import OpenSkyGameData

/// The player's place at save time. Interior `feet` are local to its cell.
nonisolated public struct SavePlayerPlace: Equatable, Sendable {
    public let cell: CellSceneLocation
    public let feet: SIMD3<Float>
    /// Radians, the camera's yaw.
    public let yaw: Float
    /// The exterior worldspace's editor ID; nil for an interior or an older save.
    public let worldspace: String?
    /// The third-person view; nil for a place that is not a load, or an older save.
    public let zoom: SaveCameraZoom?

    public init(
        cell: CellSceneLocation, feet: SIMD3<Float>, yaw: Float, worldspace: String? = nil,
        zoom: SaveCameraZoom? = nil
    ) {
        self.cell = cell
        self.feet = feet
        self.yaw = yaw
        self.worldspace = worldspace
        self.zoom = zoom
    }
}

/// The third-person view at save time
/// (docs/skyrim/camera/player-camera.md#toggle-pov-and-the-mouse-wheel).
nonisolated public struct SaveCameraZoom: Equatable, Sendable {
    /// The zoom the camera shows or glides to.
    public let target: Float
    /// The zoom a tap of the Toggle POV key glides out to.
    public let saved: Float

    /// The offset beside the orbit point the camera shows or glides to; nil in an older save.
    public let offset: SIMD3<Float>?
    /// The camera's turn around the player, yaw and pitch in radians; nil without one. A
    /// save keeps it only with an offset.
    public let freeTurn: SIMD2<Float>?

    public init(
        target: Float, saved: Float, offset: SIMD3<Float>? = nil, freeTurn: SIMD2<Float>? = nil
    ) {
        self.target = target
        self.saved = saved
        self.offset = offset
        self.freeTurn = freeTurn
    }
}
