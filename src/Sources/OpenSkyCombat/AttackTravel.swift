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

    /// The largest travel of `events` in `set`, starting from 0. An entry with the flag
    /// counts -1; one with no clip or no hit frame counts 0.
    public static func travel(
        events: [String],
        set: AnimationSet,
        clips data: AttackClipData,
        scale: Float
    ) -> Float {
        events.reduce(Float(0)) { largest, event in
            guard
                let entry = set.attacks.first(where: {
                    $0.event.caseInsensitiveCompare(event) == .orderedSame
                })
            else { return largest }
            if entry.hasNoTravel {
                return max(largest, -1)
            }
            guard
                let name = entry.clips.first,
                let clip = data.clips.clip(named: name),
                let hit = clip.triggers.first(where: { $0.name == hitFrame }),
                let motion = data.motions.motions[clip.motionIndex]
            else { return largest }
            return max(largest, simd_length(motion.offset(at: hit.time)) * scale)
        }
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
