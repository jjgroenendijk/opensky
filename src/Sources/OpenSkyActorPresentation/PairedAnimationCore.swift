// Which two actors play a paired animation, such as a kill move or a feed, and when the
// pair ends. Pure rules; `IdleCoordinator+Paired.swift` runs them.
// See docs/skyrim/animation/paired-animations.md.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

nonisolated public enum PairedAnimationCore {
    /// Every vanilla `IDLE` whose event plays a synchronized clip on two actors starts
    /// with this, such as `pa_KillMoveC` and `pa_VampireFeedStanding_Front`.
    public static let pairedEventPrefix = "pa_"
    /// Each actor's graph gets this when the pair ends, the dead victim's too.
    public static let pairEnd = "PairEnd"
    /// A living pair's actor whose graph lacks `PairEnd` gets this instead.
    public static let pairedStop = "PairedStop"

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
}

nonisolated extension PairedAnimationCore {
    /// The synced motion reaches a living actor as a velocity whose vertical part the
    /// ground drops, so it keeps its own height. A dead actor is placed on the pose whole.
    static func placedPose(
        _ pose: PairedActorPose, current: PairedActorPose?, isPlacedWhole: Bool
    ) -> PairedActorPose {
        guard !isPlacedWhole, let current else { return pose }
        return PairedActorPose(
            feet: SIMD3(pose.feet.x, pose.feet.y, current.feet.z), heading: pose.heading
        )
    }

    /// Where the clip starts an actor, from where the leader stood
    /// (docs/skyrim/animation/paired-animations.md#the-mark).
    static func mark(
        lead: PairedActorPose, leadStart: HKABonePose?, ownStart: HKABonePose?
    ) -> PairedActorPose {
        guard leadStart != ownStart else { return lead }
        return pose(at: BehaviorSynchronizedMark.mark(
            lead: matrix(lead), leadStart: leadStart ?? .identity, ownStart: ownStart ?? .identity
        ))
    }

    /// The actor's place now, moved from its mark by the clip's root track.
    static func place(
        on mark: PairedActorPose, of clip: BehaviorSynchronizedMark
    ) -> PairedActorPose {
        pose(at: clip.place(on: matrix(mark)))
    }

    private static func matrix(_ pose: PairedActorPose) -> float4x4 {
        MatrixMath.actorPlacement(
            position: pose.feet, rotation: SIMD3(0, 0, pose.heading), scale: 1
        )
    }

    /// An actor of a pair stands upright, so only the heading of the turn is kept.
    private static func pose(at place: float4x4) -> PairedActorPose {
        let feet = place.columns.3
        return PairedActorPose(
            feet: SIMD3(feet.x, feet.y, feet.z),
            heading: MatrixMath.actorAngles(of: simd_quatf(place)).z
        )
    }

    /// The partner `seconds` after the pair started, on its way from `start` to `mark`.
    /// The move is linear in time (docs/skyrim/animation/paired-animations.md#reaching-the-mark).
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

    /// True when an actor at `pose` stands on `mark`. A turning actor compares its
    /// feet and the four components of its rotation; one that keeps its heading compares
    /// its feet, once the get-to-mark time ran out.
    static func reachesMark(
        _ pose: PairedActorPose, _ mark: PairedActorPose, after seconds: Float,
        _ synchronized: BehaviorSynchronizedMark
    ) -> Bool {
        let threshold = synchronized.markErrorThreshold
        let feet = all(simd_abs(pose.feet - mark.feet) .<= SIMD3(repeating: threshold))
        guard synchronized.reorientsSupportCharacter else {
            return feet && seconds >= synchronized.getToMarkTime
        }
        let turn = simd_abs(rotation(pose.heading) - rotation(mark.heading))
        let flipped = simd_abs(rotation(pose.heading) + rotation(mark.heading))
        let rotationGap = min(turn.max(), flipped.max())
        return feet && rotationGap <= threshold
    }

    /// A turn about z as a quaternion's x, y, z, and w.
    private static func rotation(_ heading: Float) -> SIMD4<Float> {
        SIMD4(0, 0, sin(heading / 2), cos(heading / 2))
    }

    /// The share of its clip a generator must play before a stop leaves a kill cam on.
    static let earlyStopProgress: Float = 0.2

    /// True when an actor's generator stopped before `earlyStopProgress` of its clip
    /// played, with the player in the pair: the kill cam is cancelled.
    static func stoppedEarly(_ play: PairedAnimationPlay, stopped actor: ReferenceKey) -> Bool {
        play.involves(.player) && (play.clipProgress[actor] ?? 1) < earlyStopProgress
    }
}

nonisolated extension PairedAnimationPlay {
    /// A pair whose event begins with `pa_Kill` puts both actors in the kill move state;
    /// `IsInKillMove` reads it.
    public var isKillMove: Bool {
        event.lowercased().hasPrefix(PairedAnimationCore.pairedEventPrefix + "kill")
    }
}
