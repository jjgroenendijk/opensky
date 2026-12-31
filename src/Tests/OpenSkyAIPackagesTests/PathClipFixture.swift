// Clips with a root track built in code, and a graph that plays them.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

enum PathClipFixture {
    /// A clip that travels and turns evenly. `endSpeed` is the speed of its last 1/30 s.
    nonisolated static func track(
        travel: SIMD2<Float> = .zero, turn: Float = 0, seconds: Float = 1, endSpeed: Float? = nil
    ) -> ClipTrack {
        var keys = [AnimationRootMotion.TranslationKey(
            time: seconds, offset: SIMD3(travel.x, travel.y, 0)
        )]
        if let endSpeed, simd_length(travel) > 0 {
            let last = simd_normalize(travel) * endSpeed / 30
            keys.insert(AnimationRootMotion.TranslationKey(
                time: seconds - 1.0 / 30, offset: SIMD3(travel.x - last.x, travel.y - last.y, 0)
            ), at: 0)
        }
        return ClipTrack(AnimationRootMotion(
            duration: seconds, translations: keys,
            rotations: [AnimationRootMotion.RotationKey(
                time: seconds, rotation: simd_quatf(angle: turn, axis: SIMD3(0, 0, 1))
            )]
        ))
    }

    nonisolated static func clip(
        _ event: String, travel: SIMD2<Float> = .zero, turn: Float = 0, seconds: Float = 1,
        endSpeed: Float? = nil
    ) -> NPCPathClip {
        NPCPathClip(
            event: event,
            track: track(travel: travel, turn: turn, seconds: seconds, endSpeed: endSpeed)
        )
    }
}

/// Answers the path clip questions of a mover or a hold, and counts them.
@MainActor
final class FakePathClips {
    var startClips: [NPCPathClip]? = []
    var endClips: [NPCPathClip]? = []
    var set = NPCPathClipSet.ready
    var takes = true
    private(set) var asked: [ReferenceMotionFacts] = []
    private(set) var prepared: [String] = []
    private(set) var played: [String] = []
    private(set) var releases = 0

    var hooks: NPCPathClipHooks {
        NPCPathClipHooks(
            startClips: { _, facts in self.asked.append(facts)
                return self.startClips
            },
            endClips: { _, facts in self.asked.append(facts)
                return self.endClips
            },
            prepare: { _, event in self.prepared.append(event)
                return self.set
            },
            release: { _ in self.releases += 1 },
            play: { _, event in self.played.append(event)
                return self.takes
            }
        )
    }
}
