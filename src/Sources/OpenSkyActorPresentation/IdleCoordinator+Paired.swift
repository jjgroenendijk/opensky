// Paired idles: one `IDLE` starts two actors' graphs, each on its own half of one
// synchronized clip. See docs/engine/paired-animations.md.

import OpenSkyBehavior
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension IdleCoordinator {
    /// The `source` of the report a paired idle leaves.
    public static let pairedSource = "paired"

    /// The pair `actor` plays a half of, or nil.
    public func pairedAnimation(of actor: ReferenceKey) -> PairedAnimationPlay? {
        pairs.first { $0.involves(actor) }
    }

    /// Moves each partner toward its mark. A partner whose graph shows no synchronized
    /// clip one update after the start stands on the mark at once.
    func approachMarks(now: Float) {
        PairedApproach(host: self).approachMarks(now: now)
    }

    /// Ends each pair whose first synchronized clip stopped, or that ran too long.
    func endFinishedPairs(now: Float, actors: [ReferenceKey: IdleActorPresence] = [:]) {
        var finished: [PairedAnimationPlay] = []
        for index in pairs.indices {
            let stopped = PairedAnimationCore.clipStopped(in: &pairs[index]) {
                world?.synchronizedMark(of: $0) != nil
            }
            if stopped || PairedAnimationCore.hasExpired(pairs[index], now: now) {
                finished.append(pairs[index])
            }
        }
        for play in finished {
            finishPair(play, actors: actors)
        }
    }

    /// Each actor gets `PairEnd`; one whose graph lacks it gets `PairedStop` while nobody
    /// of the pair is dead. See docs/engine/paired-animations.md#ending-a-pair.
    func finishPair(_ play: PairedAnimationPlay, actors: [ReferenceKey: IdleActorPresence]) {
        endPairs(involving: play.lead)
        let anyDead = [play.lead, play.partner].contains { actors[$0]?.isDead == true }
        for actor in [play.lead, play.partner] {
            let took = world?.raiseIdleEvent(
                PairedAnimationCore.pairEnd, state: nil, on: actor
            ) == true
            if !took, !anyDead {
                _ = world?.raiseIdleEvent(PairedAnimationCore.pairedStop, state: nil, on: actor)
            }
        }
    }

    func endPairs(involving actor: ReferenceKey) {
        pairs.removeAll { $0.involves(actor) }
    }
}

extension IdleCoordinator {
    /// Moves actors to their paired idle marks.
    struct PairedApproach {
        let host: IdleCoordinator

        func approachMarks(now: Float) {
            for index in host.pairs.indices where !host.pairs[index].isAtMark {
                let play = host.pairs[index]
                guard
                    let world = host.world, let start = play.partnerStart,
                    let mark = world.pairedActorPose(of: play.lead)
                else { continue }
                let synchronized = world.synchronizedMark(of: play.partner)
                if synchronized == nil, !play.waitedForMark, play.partnerTookEvent {
                    host.pairs[index].waitedForMark = true
                    continue
                }
                let rule = synchronized
                    ?? BehaviorSynchronizedMark(getToMarkTime: 0, reorientsSupportCharacter: true)
                let seconds = now - play.start
                world.placePairedActor(
                    play.partner,
                    at: PairedAnimationCore.approach(from: start, to: mark, after: seconds, rule)
                )
                host.pairs[index].isAtMark = PairedAnimationCore.reachesMark(after: seconds, rule)
            }
        }
    }
}

extension IdleCoordinator {
    /// Starts a paired idle on both actors.
    struct PairedStart {
        let owner: IdleCoordinator
    }
}

extension IdleCoordinator.PairedStart {
    /// The lead's graph takes the idle's event and the partner's graph the partner event.
    /// Each state reads its own half of the clip, so the partner then moves to the lead's
    /// root, where both halves meet.
    @discardableResult
    func fire(_ play: PairedAnimationPlay, trace: [IdleCandidateTrace]) -> IdleReport {
        let (lead, partner) = (play.lead, play.partner)
        owner.endPairs(involving: lead)
        owner.endPairs(involving: partner)
        guard owner.world?.raiseIdleEvent(play.event, state: nil, on: lead) == true else {
            return owner.record(IdleReport(
                actor: lead, source: IdleCoordinator.pairedSource, trace: trace, chosen: play.idle,
                plan: nil, seconds: 0, failure: "the lead's graph did not take \(play.event)"
            ))
        }
        let partnerEvent = PairedAnimationCore.partnerEvent(of: play.event)
        var started = play
        started.partnerStart = owner.world?.pairedActorPose(of: partner)
        started.partnerTookEvent = owner.world?.raiseIdleEvent(
            partnerEvent,
            state: nil,
            on: partner
        )
            == true
        owner.pairs.append(started)
        return owner.record(IdleReport(
            actor: lead, source: IdleCoordinator.pairedSource, trace: trace, chosen: play.idle,
            plan: nil,
            seconds: PairedAnimationCore.maximumSeconds,
            failure: started.partnerTookEvent
                ? nil : "the partner's graph did not take \(partnerEvent)"
        ))
    }
}
