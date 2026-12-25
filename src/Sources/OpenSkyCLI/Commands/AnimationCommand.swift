// `animation <hkx-key>`: decode hkaSplineCompressedAnimation tracks (todo
// 6.3), then sample every stored frame through the shared engine decoder.
// Any malformed, NaN/inf, or unbounded transform exits 1.

import Foundation
import OpenSkyCLIArguments
import OpenSkyFormatsAnimation
import OpenSkyGameData
import simd

enum AnimationCommand {
    static func run(context: CLIContext, arguments: AnimationArguments) throws {
        let key = arguments.asset.path
        let file: HKXFile
        let animations: [HKASplineCompressedAnimation]
        let bindings: [HKAAnimationBinding]
        do {
            let data = try context.makeFileSystem().contents(forPath: key)
            file = try HKXFile(data: data)
            animations = try HKASplineCompressedAnimation.animations(in: file)
            bindings = try HKAAnimationBinding.bindings(in: file)
        } catch {
            throw CLIError.failure("cannot decode \(key): \(String(describing: error))")
        }
        guard !animations.isEmpty else {
            throw CLIError.failure("no hkaSplineCompressedAnimation in \(key)")
        }
        print("[INFO] \(key): \(animations.count) hkaSplineCompressedAnimation object(s)")
        for (index, animation) in animations.enumerated() {
            let target = HKXPointerTarget(
                sectionIndex: animation.objectSectionIndex,
                dataOffset: animation.objectDataOffset
            )
            guard let binding = bindings.first(where: { $0.animationTarget == target }) else {
                throw CLIError.failure("animation \(index) has no hkaAnimationBinding")
            }
            try validate(index: index, animation: animation, binding: binding)
            if arguments.annotations {
                printAnnotations(of: animation)
            }
            if let bone = arguments.bone, let skeleton = arguments.skeleton {
                try printTrack(
                    of: (bone, skeleton), context: context, clip: (animation, binding)
                )
            }
        }
    }

    private static func printTrack(
        of bone: (name: String, skeletonPath: String),
        context: CLIContext,
        clip: (animation: HKASplineCompressedAnimation, binding: HKAAnimationBinding)
    ) throws {
        let (animation, binding) = clip
        let boneIndex = try pairedTrack(named: bone.name, in: animation)
            ?? boneIndex(of: bone.name, skeletonPath: bone.skeletonPath, context: context)
        let track: HKABoneTrack?
        do {
            track = try animation.track(ofBone: boneIndex, binding: binding)
        } catch {
            throw CLIError.failure("bone track failed: \(String(describing: error))")
        }
        printFrames(of: track, boneName: bone.name, boneIndex: boneIndex)
    }

    /// A paired clip has no bone numbers of one skeleton: its tracks carry the names.
    private static func pairedTrack(
        named name: String, in animation: HKASplineCompressedAnimation
    ) -> Int? {
        let names = animation.annotationTracks.map { $0.name?.lowercased() ?? "" }
        guard names.contains(where: { $0.hasPrefix("2_") }) else { return nil }
        return names.firstIndex(of: name.lowercased())
    }

    private static func boneIndex(
        of boneName: String, skeletonPath: String, context: CLIContext
    ) throws -> Int {
        let skeletons: [HKASkeleton]
        do {
            let data = try context.makeFileSystem().contents(forPath: skeletonPath)
            skeletons = try HKASkeleton.skeletons(in: HKXFile(data: data))
        } catch {
            throw CLIError.failure("cannot decode \(skeletonPath): \(String(describing: error))")
        }
        let wanted = boneName.lowercased()
        guard let boneIndex = skeletons.lazy.compactMap({ skeleton in
            skeleton.boneNames.firstIndex { $0.lowercased() == wanted }
        }).first else {
            throw CLIError.failure("no bone named \"\(boneName)\" in \(skeletonPath)")
        }
        return boneIndex
    }

    private static func printFrames(of track: HKABoneTrack?, boneName: String, boneIndex: Int) {
        guard let track else {
            print("  bone \(boneName) (index \(boneIndex)): no track in this clip")
            return
        }
        print("  bone \(boneName) (index \(boneIndex)): time s, x y z, yaw pitch roll degrees")
        for frame in track.frames {
            let place = frame.translation
            let angles = frame.yawPitchRollDegrees
            print(unsafe String(
                format: "    %.4f  %.3f %.3f %.3f  %.3f %.3f %.3f",
                frame.time, place.x, place.y, place.z, angles.x, angles.y, angles.z
            ))
        }
        let names = ["x", "y", "z", "yaw", "pitch", "roll"]
        let ranges = track.translationRanges + track.rotationRanges
        let parts = zip(names, ranges).map { name, range in
            unsafe String(
                format: "%@ %.3f...%.3f (%.3f)",
                name, range.minimum, range.maximum, range.span
            )
        }
        print("  bone \(boneName) range: " + parts.joined(separator: ", "))
    }

    /// A paired clip names its tracks after the bones of both actors, so the track
    /// tells whose events an annotation carries.
    private static func printAnnotations(of animation: HKASplineCompressedAnimation) {
        let names = animation.annotationTracks.map { $0.name ?? "" }
        var groups: [TrackGroup] = []
        for (index, name) in names.enumerated() {
            let digits = name.prefix { $0.isASCII && $0.isNumber }
            let prefix = name.dropFirst(digits.count).first == "_" ? digits + "_" : ""
            if let last = groups.last, last.prefix == prefix {
                groups[groups.count - 1].count += 1
            } else {
                groups.append(TrackGroup(prefix: String(prefix), first: index, count: 1))
            }
        }
        for group in groups {
            let shown = group.prefix.isEmpty ? "no prefix" : "prefix \(group.prefix)"
            print(
                "  tracks \(group.first)...\(group.first + group.count - 1): \(shown), "
                    + "first \"\(names[group.first])\""
            )
        }
        for (index, track) in animation.annotationTracks.enumerated()
            where !track.annotations.isEmpty
        {
            print("  annotation track \(index) \"\(track.name ?? "")\"")
            for annotation in track.annotations {
                print(unsafe "    \(String(format: "%.3f", annotation.time)) \(annotation.text)")
            }
        }
    }

    private static func validate(
        index: Int,
        animation: HKASplineCompressedAnimation,
        binding: HKAAnimationBinding
    ) throws {
        var translationMaximum: Float = 0
        var scaleMaximum: Float = 0
        var quaternionNormMinimum = Float.greatestFiniteMagnitude
        var quaternionNormMaximum: Float = 0
        do {
            for frame in 0 ..< animation.frameCount {
                let time = frame == animation.frameCount - 1
                    ? animation.duration
                    : Float(frame) * animation.frameDuration
                let samples = try animation.boneLocalTransforms(at: time, binding: binding)
                for sample in samples {
                    let pose = sample.pose
                    translationMaximum = max(translationMaximum, maxAbs(pose.translation))
                    scaleMaximum = max(scaleMaximum, maxAbs(pose.scale))
                    let norm = simd_length(pose.rotation.vector)
                    quaternionNormMinimum = min(quaternionNormMinimum, norm)
                    quaternionNormMaximum = max(quaternionNormMaximum, norm)
                }
            }
        } catch {
            throw CLIError.failure(
                "animation \(index) sample failed: \(String(describing: error))"
            )
        }
        let durationText = unsafe "duration \(String(format: "%.6f", animation.duration)) s"
        print(
            "animation \(index): \(animation.frameCount) frames x "
                + "\(animation.transformTrackCount) tracks, \(animation.blockCount) blocks, "
                + durationText
        )
        let mapping = binding.transformTrackToBoneIndices.isEmpty ? "identity" : "explicit"
        print(
            "  bone mapping \(mapping): \(animation.transformTrackCount) samples, "
                + "skeleton \(binding.originalSkeletonName ?? "<unnamed>")"
        )
        let translationMax = unsafe "\(String(format: "%.6f", translationMaximum)), scale max "
        let scaleMax = unsafe "\(String(format: "%.6f", scaleMaximum)), quaternion norm "
        let normMin = unsafe "\(String(format: "%.6f", quaternionNormMinimum))..."
        let normMax = unsafe String(format: "%.6f", quaternionNormMaximum)
        print(
            "  full duration finite + bounded: translation max "
                + translationMax
                + scaleMax
                + normMin
                + normMax
        )
    }

    private static func maxAbs(_ value: SIMD3<Float>) -> Float {
        max(abs(value.x), abs(value.y), abs(value.z))
    }
}

/// A run of tracks that share one bone-name prefix.
private struct TrackGroup {
    let prefix: String
    let first: Int
    var count: Int
}
