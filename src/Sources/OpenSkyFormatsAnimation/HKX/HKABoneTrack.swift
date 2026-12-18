// One bone's local transform at every stored frame of a spline clip, and the range each
// axis covers. Probes use it to read how a clip moves one bone, such as a camera bone.

import Foundation
public import simd

/// A bone's local translation and rotation at one frame time.
nonisolated public struct HKABoneTrackFrame: Equatable, Sendable {
    public let time: Float
    public let translation: SIMD3<Float>
    public let rotation: simd_quatf

    public init(time: Float, translation: SIMD3<Float>, rotation: simd_quatf) {
        self.time = time
        self.translation = translation
        self.rotation = rotation
    }

    /// Yaw, pitch, and roll in degrees, in the bone's parent space with Z up: the rotation is
    /// `Rz(yaw) * Rx(pitch) * Ry(roll)`. Pitch lies in -90 ... 90.
    public var yawPitchRollDegrees: SIMD3<Float> {
        let matrix = float3x3(rotation)
        // matrix[column][row]. For Rz * Rx * Ry, row 2 column 1 is sin(pitch).
        let sinePitch = min(max(matrix[1][2], -1), 1)
        let pitch = asinf(sinePitch)
        let yaw: Float
        let roll: Float
        if abs(sinePitch) < 0.999_99 {
            yaw = atan2f(-matrix[1][0], matrix[1][1])
            roll = atan2f(-matrix[0][2], matrix[2][2])
        } else {
            yaw = atan2f(matrix[0][1], matrix[0][0])
            roll = 0
        }
        return SIMD3<Float>(yaw, pitch, roll) * (180 / .pi)
    }
}

/// The lowest and highest value of one axis over a track.
nonisolated public struct HKABoneAxisRange: Equatable, Sendable {
    public let minimum: Float
    public let maximum: Float

    public var span: Float {
        maximum - minimum
    }

    public init(minimum: Float, maximum: Float) {
        self.minimum = minimum
        self.maximum = maximum
    }
}

/// A bone's frames over a whole clip.
nonisolated public struct HKABoneTrack: Equatable, Sendable {
    public let boneIndex: Int
    public let frames: [HKABoneTrackFrame]

    public init(boneIndex: Int, frames: [HKABoneTrackFrame]) {
        self.boneIndex = boneIndex
        self.frames = frames
    }

    /// The range of x, y, and z of the translation, in game units. Empty without frames.
    public var translationRanges: [HKABoneAxisRange] {
        Self.ranges(frames.map(\.translation))
    }

    /// The range of yaw, pitch, and roll, in degrees. Each angle is unwrapped from frame to
    /// frame, so a turn through 180 degrees does not count as a full circle.
    public var rotationRanges: [HKABoneAxisRange] {
        var angles: [SIMD3<Float>] = []
        angles.reserveCapacity(frames.count)
        for frame in frames {
            var next = frame.yawPitchRollDegrees
            if let previous = angles.last {
                let turns = ((previous - next) / Float(360)).rounded(.toNearestOrEven)
                next += turns * Float(360)
            }
            angles.append(next)
        }
        return Self.ranges(angles)
    }

    private static func ranges(_ values: [SIMD3<Float>]) -> [HKABoneAxisRange] {
        guard let first = values.first else { return [] }
        let low = values.reduce(first) { simd_min($0, $1) }
        let high = values.reduce(first) { simd_max($0, $1) }
        return (0 ..< 3).map { HKABoneAxisRange(minimum: low[$0], maximum: high[$0]) }
    }
}

nonisolated extension HKASplineCompressedAnimation {
    /// The stored frame times: one per frame, the last at `duration`.
    public var frameTimes: [Float] {
        (0 ..< frameCount).map { frame in
            frame == frameCount - 1 ? duration : Float(frame) * frameDuration
        }
    }

    /// The local transform of skeleton bone `boneIndex` at every stored frame, or nil when no
    /// transform track drives that bone.
    public func track(
        ofBone boneIndex: Int, binding: HKAAnimationBinding
    ) throws -> HKABoneTrack? {
        let trackIndex = (0 ..< transformTrackCount).first {
            binding.boneIndex(ofTrack: $0) == boneIndex
        }
        guard let trackIndex else { return nil }
        var frames: [HKABoneTrackFrame] = []
        frames.reserveCapacity(frameCount)
        for time in frameTimes {
            let pose = try localTransforms(at: time)[trackIndex]
            frames.append(HKABoneTrackFrame(
                time: time, translation: pose.translation, rotation: pose.rotation
            ))
        }
        return HKABoneTrack(boneIndex: boneIndex, frames: frames)
    }
}
