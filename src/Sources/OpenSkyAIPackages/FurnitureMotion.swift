// Where an actor's root is while an entry or exit clip carries it into or out of a
// seat. The clip's root motion is relative to where the clip starts.
// See docs/skyrim/world/furniture.md.

import Foundation
import OpenSkyPlayer
public import OpenSkyWorldInterface
import simd

/// An entry or exit clip's root motion at one moment, from the idle runtime.
nonisolated public struct FurnitureMotionSample: Equatable, Sendable {
    public let track: ClipTrack
    /// Seconds into the clip.
    public let elapsed: Float
    /// False for an idle a script played over the seat, such as the Helgen reaction.
    public var isSeatClip = true

    public init(_ track: ClipTrack, elapsed: Float) {
        self.track = track
        self.elapsed = elapsed
    }

    public var offset: SIMD3<Float> {
        track.rootOffset(at: elapsed)
    }

    /// Counter-clockwise radians.
    public var yaw: Float {
        track.yaw(at: elapsed)
    }

    public var isFinished: Bool {
        elapsed >= track.seconds
    }
}

nonisolated extension FurnitureSeat {
    /// An entry clip whose start is not known, such as after a load: it starts where its motion
    /// leads back from the seat.
    public func enteringPose(_ sample: FurnitureMotionSample) -> FurniturePose {
        seatedPose.start(of: sample.track).moved(by: sample.offset, turning: sample.yaw)
    }

    /// The clip of an actor that stands at `start` carries it, and a correction spread over the
    /// clip ends it on the seat (docs/skyrim/ai/path-animations.md#how-the-clip-moves-the-actor).
    func enteringPose(_ sample: FurnitureMotionSample, from start: FurniturePose) -> FurniturePose {
        let track = sample.track
        let place = ClipMotion(track, from: start.clipPlace, to: seatedPose.clipPlace, flow: nil)
            .place(at: sample.elapsed)
        let missing = root.z - start.root.z - track.rootOffset(at: track.seconds).z
        let height = start.root.z + sample.offset.z
            + ClipMotion.corrected(missing, by: track, at: sample.elapsed)
        return FurniturePose(
            root: SIMD3(place.position, height), heading: NPCYawMath.heading(fromYaw: place.yaw)
        )
    }

    /// An exit clip starts on the seat.
    public func leavingPose(_ sample: FurnitureMotionSample) -> FurniturePose {
        seatedPose.moved(by: sample.offset, turning: sample.yaw)
    }

    /// Without an exit motion the actor stands `standDistance` out on its entry side.
    public func standingPose(entry: UInt16) -> FurniturePose {
        FurniturePose(root: standPoint(entry: entry), heading: heading)
    }
}

nonisolated extension FurniturePose {
    fileprivate var clipPlace: ClipPlace {
        ClipPlace(position: SIMD2(root.x, root.y), yaw: NPCYawMath.yaw(fromHeading: heading))
    }
}
