// What a stuck arrow holds on to, so that it follows a loose or animated object.
// See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import simd

nonisolated public struct ArrowHold: Equatable, Sendable {
    public let host: FormID
    /// The moving part it struck, such as one leaf of a door. Nil for the whole object.
    public let part: Int?
    /// The arrow in the frame of what it holds on to.
    private let local: float4x4
    private var last: float4x4
    /// The host moved in the last update.
    public private(set) var isMoving = false
    public private(set) var hasMoved = false

    /// `pose` is where the host is as the arrow sticks at `placement`.
    public init(
        host: FormID, part: Int?, pose: float4x4, placement: PlacedReference.Placement
    ) {
        self.host = host
        self.part = part
        local = pose.inverse * MatrixMath.placement(
            position: placement.position, rotation: placement.rotation, scale: 1
        )
        last = pose
    }

    /// What an update does with the arrow.
    public enum Step: Equatable, Sendable {
        case rests
        case moves(PlacedReference.Placement)
        /// The host came to rest here.
        case settles
    }

    public mutating func follow(_ pose: float4x4) -> Step {
        guard pose != last else {
            defer { isMoving = false }
            return isMoving ? .settles : .rests
        }
        last = pose
        isMoving = true
        hasMoved = true
        let arrow = pose * local
        return .moves(PlacedReference.Placement(
            position: SIMD3(arrow.columns.3.x, arrow.columns.3.y, arrow.columns.3.z),
            rotation: MatrixMath.eulerAngles(of: MatrixMath.orientation(of: arrow))
        ))
    }
}
