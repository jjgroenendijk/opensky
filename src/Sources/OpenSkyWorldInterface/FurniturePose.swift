// Where an actor is on its way onto a seat, and the entry it takes.
// See docs/skyrim/world/furniture.md#the-entry-point.

import Foundation
import simd

/// A root position and a facing.
nonisolated public struct FurniturePose: Equatable, Sendable {
    public let root: SIMD3<Float>
    /// Clockwise radians, as a reference's z rotation.
    public let heading: Float

    public init(root: SIMD3<Float>, heading: Float) {
        self.root = root
        self.heading = heading
    }

    /// Moves by an offset in this pose's own frame (+x right, +y forward) and turns by
    /// `yaw` counter-clockwise radians, as clip root motion does.
    public func moved(by offset: SIMD3<Float>, turning yaw: Float) -> FurniturePose {
        let forward = SIMD2(sin(heading), cos(heading))
        let right = SIMD2(forward.y, -forward.x)
        let step = right * offset.x + forward * offset.y
        return FurniturePose(root: root + SIMD3(step.x, step.y, offset.z), heading: heading - yaw)
    }

    /// Where a clip that ends on this pose after `offset` and `yaw` started.
    public func start(beforeMoving offset: SIMD3<Float>, turning yaw: Float) -> FurniturePose {
        let turned = FurniturePose(root: root, heading: heading + yaw)
        let step = turned.moved(by: offset, turning: 0).root - root
        return FurniturePose(root: root - step, heading: turned.heading)
    }

    /// Where `track` starts when it ends here.
    public func start(of track: ClipTrack) -> FurniturePose {
        start(beforeMoving: track.rootOffset(at: track.seconds), turning: track.turn)
    }
}

/// One way into a seat: its side, and where the clip of its idle starts.
nonisolated public struct FurnitureEntry: Equatable, Sendable {
    /// 1 front, 2 behind, 4 right, 8 left, 16 up, 0 for a seat without sides.
    public let side: UInt16
    public let pose: FurniturePose
    /// False when the clip has no motion data, so its actor is put on the seat.
    public let hasMotion: Bool

    public init(side: UInt16, pose: FurniturePose, hasMotion: Bool) {
        self.side = side
        self.pose = pose
        self.hasMotion = hasMotion
    }

    /// The entry of `side` onto `seat` by the clip with `track`.
    public init(side: UInt16, onto seat: FurnitureSeat, by track: ClipTrack?) {
        self.init(
            side: side, pose: track.map(seat.seatedPose.start) ?? seat.seatedPose,
            hasMotion: track != nil
        )
    }
}

/// The entry an actor takes, chosen when its path is made.
nonisolated public enum FurnitureEntryChoice: Equatable, Sendable {
    /// No side has an entry idle whose conditions pass.
    case noIdle
    /// The motion of an entry clip still loads.
    case loading
    case chosen(FurnitureEntry)
}

nonisolated extension FurnitureSeat {
    public var seatedPose: FurniturePose {
        FurniturePose(root: root, heading: heading)
    }
}
