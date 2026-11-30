// Which two actors play a paired animation, such as a kill move or a feed, and when the
// pair ends. Pure rules; `IdleCoordinator+Paired.swift` runs them.
// See docs/engine/paired-animations.md.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsESM
public import OpenSkyWorldInterface

nonisolated public enum PairedAnimationCore {
    /// Every vanilla `IDLE` whose event plays a synchronized clip on two actors starts
    /// with this, such as `pa_KillMoveC` and `pa_VampireFeedStanding_Front`.
    public static let pairedEventPrefix = "pa_"
    /// Each actor's graph gets this when the pair ends, the dead victim's too.
    public static let pairEnd = "PairEnd"
    /// A living pair's actor whose graph lacks `PairEnd` gets this instead.
    public static let pairedStop = "PairedStop"
    /// A pair whose synchronized clips never stop ends after this long. [WARNING] OpenSky's
    /// choice: the game has no limit, and the longest vanilla paired clip found is shorter.
    static let maximumSeconds: Float = 30

    /// True when an `IDLE` with this event plays on two actors.
    public static func isPaired(event: String) -> Bool {
        event.lowercased().hasPrefix(pairedEventPrefix)
    }

    /// The partner's graph takes the lead's event with `pa_` toggled: `pa_KillMoveC` leads
    /// the victim to `NPC_KillMoveC` as `KillMoveC`, and the rider's `HorseEnter` the horse
    /// as `pa_HorseEnter`. Read from the install's graphs.
    static func partnerEvent(of event: String) -> String {
        isPaired(event: event) ? String(event.dropFirst(pairedEventPrefix.count))
            : pairedEventPrefix + event
    }

    /// Notes whose graphs run their synchronized clip now. True once the clip of an actor
    /// that ran one stopped: the first such stop ends the pair for both actors.
    static func clipStopped(
        in play: inout PairedAnimationPlay, running: (ReferenceKey) -> Bool
    ) -> Bool {
        for actor in [play.lead, play.partner] {
            if running(actor) {
                play.synchronizedActors.insert(actor)
            } else if play.synchronizedActors.contains(actor) {
                return true
            }
        }
        return false
    }

    static func hasExpired(_ play: PairedAnimationPlay, now: Float) -> Bool {
        now - play.start >= maximumSeconds || now < play.start
    }
}

nonisolated extension PairedAnimationCore {
    /// The partner `seconds` after the pair started, on its way from `start` to `mark`.
    /// The move is linear in time (docs/engine/paired-animations.md#reaching-the-mark).
    static func approach(
        from start: PairedActorPose, to mark: PairedActorPose, after seconds: Float,
        _ synchronized: BehaviorSynchronizedMark
    ) -> PairedActorPose {
        guard synchronized.reorientsSupportCharacter else {
            return PairedActorPose(feet: mark.feet, heading: start.heading)
        }
        let time = synchronized.getToMarkTime
        let progress = time > 0 && seconds.isFinite ? min(max(seconds / time, 0), 1) : 1
        let turn = remainder(mark.heading - start.heading, 2 * Float.pi)
        return PairedActorPose(
            feet: start.feet + (mark.feet - start.feet) * progress,
            heading: progress >= 1 ? mark.heading : start.heading + turn * progress
        )
    }

    static func reachesMark(after seconds: Float, _ synchronized: BehaviorSynchronizedMark)
        -> Bool
    {
        !synchronized.reorientsSupportCharacter || seconds >= synchronized.getToMarkTime
    }
}

nonisolated extension PairedAnimationPlay {
    /// The kill-move idles all send `pa_KillMove...`. [WARNING] OpenSky's reading of the
    /// event names; `IsInKillMove` reads it.
    public var isKillMove: Bool {
        event.lowercased().hasPrefix(PairedAnimationCore.pairedEventPrefix + "killmove")
    }
}
