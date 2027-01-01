import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// One marker the map knows: where it is and its effective state.
nonisolated public struct MapMarkerSite: Equatable, Sendable {
    public let key: ReferenceKey
    public let name: String
    public let position: SIMD3<Float>
    public var state: MapMarkerState
    /// The `TNAM` marker type, which is also the map movie's icon index.
    public let iconType: UInt8
    /// The marker's location was cleared at least once.
    public var wasCleared = false
    /// The marker's own discovery distance (`XRDS`); zero takes the game setting's.
    public var revealRadius: Float = 0

    public init(
        key: ReferenceKey,
        name: String,
        position: SIMD3<Float>,
        state: MapMarkerState,
        iconType: UInt8 = 0
    ) {
        self.key = key
        self.name = name
        self.position = position
        self.state = state
        self.iconType = iconType
    }
}

/// A map marker for the HUD compass: a travel target shows as a location, any other one as
/// undiscovered.
nonisolated public struct CompassLocation: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let isTravelTarget: Bool
    /// The `TNAM` marker type.
    public let iconType: UInt8

    public init(position: SIMD3<Float>, isTravelTarget: Bool, iconType: UInt8 = 0) {
        self.position = position
        self.isTravelTarget = isTravelTarget
        self.iconType = iconType
    }
}
