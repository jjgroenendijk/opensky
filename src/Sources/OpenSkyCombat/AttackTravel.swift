// How far an actor's attack clips carry it up to their hits, and the two body radii the
// melee range gate adds. See docs/skyrim/combat/attack-data.md.

import Foundation
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
import simd

/// A project's clip list and the root motion of each clip.
nonisolated public struct AttackClipData: Sendable {
    public let clips: AnimationDataProject
    public let motions: AnimationMotionTable

    public init(clips: AnimationDataProject, motions: AnimationMotionTable) {
        self.clips = clips
        self.motions = motions
    }
}

nonisolated public enum AttackTravel {
    /// The radius of a body whose bounds have no forward size.
    static let defaultRadius: Float = 16
    /// The clip annotation an attack's travel is read at.
    static let hitFrame = "HitFrame"

    /// The largest travel of `events` in `set`, starting from 0, so an entry with the flag, with
    /// no clip, or with no hit frame counts for nothing.
    public static func travel(
        events: [String],
        set: AnimationSet,
        clips data: AttackClipData,
        scale: Float
    ) -> Float {
        let clips = clips(set: set, clips: data)
        return events.reduce(Float(0)) { largest, event in
            guard let clip = clips[event.lowercased()], !clip.hasNoTravel else { return largest }
            return max(largest, simd_length(clip.hitOffset) * scale)
        }
    }

    /// The first clip of each attack in `set`, by its lowercased event. An attack with no clip
    /// or no hit frame is left out, because it is never picked.
    public static func clips(
        set: AnimationSet, clips data: AttackClipData
    ) -> [String: AttackClipReach] {
        var reaches: [String: AttackClipReach] = [:]
        for entry in set.attacks where reaches[entry.event.lowercased()] == nil {
            guard
                let clip = entry.clips.first.flatMap({ data.clips.clip(named: $0) }),
                let hit = clip.triggers.first(where: { $0.name == hitFrame })
            else { continue }
            let motion = data.motions.motions[clip.motionIndex]
            reaches[entry.event.lowercased()] = AttackClipReach(
                hitSeconds: hit.time, hitOffset: motion?.offset(at: hit.time) ?? .zero,
                endOffset: motion.map { $0.offset(at: $0.duration) } ?? .zero,
                hasNoTravel: entry.hasNoTravel
            )
        }
        return reaches
    }

    /// A body's radius: the forward half size of its bounds times its scale.
    static func radius(forwardHalfSize: Float?, scale: Float) -> Float {
        guard let forwardHalfSize, forwardHalfSize > 0 else { return defaultRadius * scale }
        return forwardHalfSize * scale
    }

    /// Half the width (X) and half the depth (Y, forward) of `bounds`.
    public static func flatHalfSize(of bounds: ObjectBounds) -> SIMD2<Float> {
        SIMD2(
            Float(Int(bounds.maximum.x) - Int(bounds.minimum.x)) / 2,
            Float(Int(bounds.maximum.y) - Int(bounds.minimum.y)) / 2
        )
    }

    /// The project a behaviour graph file names: `Actors\Character\DefaultMale.hkx` gives
    /// `defaultmale`.
    public static func projectName(graphPath path: String) -> String? {
        let file = path.split(separator: "\\").last.map { $0.lowercased() } ?? ""
        let suffix = ".hkx"
        return file.hasSuffix(suffix) ? String(file.dropLast(suffix.count)) : nil
    }
}
