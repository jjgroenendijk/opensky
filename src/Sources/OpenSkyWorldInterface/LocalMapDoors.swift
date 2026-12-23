// Which doors the local map marks. See docs/skyrim/ui/local-map.md#door-markers.

import Foundation
public import OpenSkyFormatsESM
import simd

/// A placed reference that hides the door markers of a part of an interior.
nonisolated public struct LocalMapHidePlane: Equatable, Sendable {
    /// A plane of scale 1 is this wide.
    static let side: Float = 512

    let centre: SIMD2<Float>
    let halfSide: Float
    /// Radians clockwise.
    let turn: Float

    public init(placement: PlacedReference.Placement, scale: Float) {
        centre = SIMD2(placement.position.x, placement.position.y)
        halfSide = Self.side * scale / 2
        turn = placement.rotation.z
    }

    /// Whether the plane hides a point. The heights of both do not count.
    public func hides(_ point: SIMD2<Float>) -> Bool {
        let offset = point - centre
        let across = offset.x * cos(turn) - offset.y * sin(turn)
        let along = offset.x * sin(turn) + offset.y * cos(turn)
        return max(abs(across), abs(along)) <= halfSide
    }
}

/// A load door or a random door, as the local map marks it.
nonisolated public struct LocalMapDoor: Equatable, Sendable {
    public let key: ReferenceKey
    /// Where the door leads; empty when it has no name.
    public let name: String
    public let position: SIMD3<Float>

    public init(key: ReferenceKey, name: String, position: SIMD3<Float>) {
        self.key = key
        self.name = name
        self.position = position
    }

    /// Whether the player has seen one of the corners of the fog square the door stands in,
    /// and no plane hides it. `interior` is the cell indoors.
    public func isShown(
        fog: LocalMapFogState, interior: FormID?, planes: [LocalMapHidePlane]
    ) -> Bool {
        let point = SIMD2(position.x, position.y)
        let size = LocalMapFogState.squareSize
        let corner = (point / size).rounded(.down) * size
        let steps: [SIMD2<Float>] = [[0, 0], [1, 0], [0, 1], [1, 1]]
        let isSeen = steps.contains { fog.isSeen(at: corner + $0 * size, interior: interior) }
        return isSeen && !planes.contains { $0.hides(point) }
    }
}
