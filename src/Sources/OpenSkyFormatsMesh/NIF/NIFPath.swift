// The path an `NiPathInterpolator` moves a node along: `NiPosData` points, and
// `NiFloatData` keys that give the fraction of the path at each time.
// Layout: docs/skyrim/formats/nif-controllers.md#interpolators.

import Foundation
import OpenSkyFormatsCore
import simd

nonisolated public struct NIFPath: Equatable, Sendable {
    public let points: [NIFKey<SIMD3<Float>>]
    /// The percent by time in seconds.
    public let percent: [NIFKey<Float>]
    /// Equal fractions cover equal distances, and the times of the points play no part. Without
    /// it, the percent is a time of the points.
    public let hasConstantVelocity: Bool
    /// The lengths of the segments, for a path with constant velocity.
    let lengths: NIFPathLengths?
    /// The flags, bank, smoothing, and follow axis.
    public let interpolator: NIFPathInterpolator
    /// The largest bend along the path, the scale a bank is measured against.
    private(set) var maximumCurvature: Float = 0

    /// The path of the `NiPathInterpolator` at `ref`; nil for another block type.
    init?(interpolatorRef ref: Int32, file: NIFFile) throws {
        guard ref >= 0, Int(ref) < file.blocks.count else { return nil }
        let block = file.blocks[Int(ref)]
        guard block.typeName == NIFPathInterpolator.typeName else { return nil }
        var reader = BinaryReader(block.data)
        let path = try NIFPathInterpolator(reader: &reader)
        points = try Self.keys(path.pathDataRef, "NiPosData", file) { try $0.readVector3() }
        percent = try Self.keys(path.percentDataRef, "NiFloatData", file) { try $0.readFloat32() }
        hasConstantVelocity = path.hasConstantVelocity
        lengths = path.hasConstantVelocity ? NIFPathLengths(points: points) : nil
        interpolator = path
        if path.banks {
            maximumCurvature = largestCurvature()
        }
    }

    /// The percents from the start of the path to its end.
    var range: ClosedRange<Float> {
        guard !hasConstantVelocity, let first = points.first, let last = points.last else {
            return 0 ... 1
        }
        return first.time ... max(first.time, last.time)
    }

    /// The percent at `time` seconds, brought into `range`
    /// (docs/skyrim/formats/nif-controllers.md#the-place-on-a-path).
    public func fraction(at time: Float) -> Float {
        let percent = NIFKeySampler.float(percent, at: time) ?? 0
        return hasConstantVelocity ? Self.wrapped(percent) : clamped(percent)
    }

    /// Exactly 1 is the end, above it only the fraction stays, and a negative percent counts
    /// back from the end.
    static func wrapped(_ percent: Float) -> Float {
        guard percent.isFinite else { return 0 }
        if percent > 1 {
            return percent - percent.rounded(.down)
        }
        return percent < 0 ? percent - percent.rounded(.towardZero) + 1 : percent
    }

    func clamped(_ fraction: Float) -> Float {
        simd_clamp(fraction, range.lowerBound, range.upperBound)
    }

    /// The point on the path at `time` seconds; nil without points.
    public func position(at time: Float) -> SIMD3<Float>? {
        position(atFraction: fraction(at: time))
    }

    /// The point at a percent of `range`; nil without points.
    public func position(atFraction fraction: Float) -> SIMD3<Float>? {
        guard let segment = segment(atFraction: fraction) else { return points.first?.value }
        return NIFKeySampler.between(
            points[segment.index], points[segment.index + 1], segment.local
        )
    }

    private static func keys<Value>(
        _ ref: Int32,
        _ type: String,
        _ file: NIFFile,
        value: (inout BinaryReader) throws -> Value
    ) throws -> [NIFKey<Value>] {
        guard ref >= 0, Int(ref) < file.blocks.count else { return [] }
        let block = file.blocks[Int(ref)]
        guard block.typeName == type else {
            throw NIFError.malformed("path interpolator data is \(block.typeName), not \(type)")
        }
        var reader = BinaryReader(block.data)
        return try NIFTransformData.keyGroup(&reader, value: value)
    }
}

/// A `BSFrustumFOVController`'s horizontal field of view keys, degrees.
nonisolated public struct NIFFieldOfViewTrack: Equatable, Sendable {
    public let timing: ControllerTiming
    public let degrees: [NIFKey<Float>]

    /// The first field of view controller on the chain from `ref`; nil when none.
    init?(controllerRef ref: Int32, file: NIFFile) throws {
        var next = ref
        var visited: Set<Int32> = []
        while next >= 0, Int(next) < file.blocks.count, visited.insert(next).inserted {
            let block = file.blocks[Int(next)]
            var reader = BinaryReader(block.data)
            let controller = try NIFTimeController(reader: &reader)
            if block.typeName == NIFPlainController.Kind.frustumFieldOfView.rawValue {
                timing = controller.timing
                degrees = try NIFFile.ParticleControllerDecoder.floatKeys(
                    reader.readNIFRef(),
                    file: file
                )
                return
            }
            next = controller.nextControllerRef
        }
        return nil
    }

    /// Radians at `time` seconds of the camera's own clock; nil without keys.
    public func horizontalFieldOfView(at time: Float) -> Float? {
        NIFKeySampler.float(degrees, at: timing.controllerTime(at: time)).map { $0 * .pi / 180 }
    }
}
