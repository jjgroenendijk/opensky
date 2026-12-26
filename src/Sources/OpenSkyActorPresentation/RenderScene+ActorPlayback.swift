// Finds the animation objects that draw one placed actor.

public import OpenSkyFormatsESM
public import OpenSkyRendering
public import OpenSkyWorldInterface

nonisolated extension RenderScene {
    /// Nil for a static actor the animation layer found no rig for.
    public func actorPlayback(for actor: FormID) -> ActorAnimationPlayback? {
        animations.lazy
            .compactMap { $0 as? ActorAnimationPlayback }
            .first { $0.actor == actor && !$0.posesSeveredHead }
    }

    /// The playback of `actor`'s cut head, or nil while the head is on.
    public func severedHeadPlayback(for actor: FormID) -> ActorAnimationPlayback? {
        animations.lazy
            .compactMap { $0 as? ActorAnimationPlayback }
            .first { $0.actor == actor && $0.posesSeveredHead }
    }

    /// Each actor whose body this scene built again goes on with what `old` drew it playing.
    public func continueActors(of old: RenderScene) {
        let before = old.bodyPlaybacks
        let now = bodyPlaybacks
        for (actor, playback) in now {
            if let replaced = before[actor], replaced !== playback {
                playback.continuePlaying(from: replaced)
            }
        }
    }

    private var bodyPlaybacks: [FormID: ActorAnimationPlayback] {
        let bodies = animations.lazy
            .compactMap { $0 as? ActorAnimationPlayback }
            .filter { !$0.posesSeveredHead }
        return Dictionary(bodies.map { ($0.actor, $0) }) { first, _ in first }
    }

    public func faceMorphPlayback(for actor: FormID) -> FaceMorphPlayback? {
        animations.lazy
            .compactMap { $0 as? FaceMorphPlayback }
            .first { $0.actor == actor }
    }
}
