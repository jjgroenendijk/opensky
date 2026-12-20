// Paired idles: one `IDLE` starts two actors' graphs, each on its own half of one
// synchronized clip. See docs/skyrim/animation/paired-animations.md.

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

    /// Moves each pair's mover toward its mark, and holds the synchronized clips until
    /// it stands there. A partner whose graph shows no synchronized clip one update
    /// after the start stands on the mark at once.
    func approachMarks(now: Float) {
        PairedApproach(host: self).approachMarks(now: now)
    }

    /// Ends each pair whose first synchronized clip stopped, or that ran too long. A
    /// clip that stops early with the player in the pair cancels the kill cam.
    func endFinishedPairs(now: Float, actors: [ReferenceKey: IdleActorPresence] = [:]) {
        for play in PairEnds(owner: self).finished(now: now) {
            finishPair(play, actors: actors)
        }
    }

    /// Each actor gets `PairEnd`; one whose graph does not handle it gets `PairedStop` while
    /// nobody of the pair is dead, once its graph has run. See
    /// docs/skyrim/animation/paired-animations.md#ending-a-pair.
    func finishPair(_ play: PairedAnimationPlay, actors: [ReferenceKey: IdleActorPresence]) {
        endPairs(involving: play.lead)
        for actor in [play.lead, play.partner] {
            world?.holdSynchronizedClips(false, of: actor)
        }
        let anyDead = [play.lead, play.partner].contains { actors[$0]?.isDead == true }
        for actor in [play.lead, play.partner] {
            let took = world?.raiseIdleEvent(
                PairedAnimationCore.pairEnd, state: nil, on: actor
            ) == true
            guard !anyDead else { continue }
            if took {
                pairEndChecks.append(PairEndCheck(actor: actor))
            } else {
                _ = world?.raiseIdleEvent(PairedAnimationCore.pairedStop, state: nil, on: actor)
            }
        }
    }

    /// Sends `PairedStop` to each actor whose graph ran without handling `PairEnd`. An
    /// actor whose graph does not run for `PairEndCheck.maximumWaits` updates is dropped.
    func settlePairEnds() {
        pairEndChecks = pairEndChecks.compactMap { check in
            switch world?.idleEventHandled(PairedAnimationCore.pairEnd, on: check.actor) {
            case false?:
                _ = world?.raiseIdleEvent(
                    PairedAnimationCore.pairedStop, state: nil, on: check.actor
                )
                return nil
            case nil where check.waits < PairEndCheck.maximumWaits:
                return PairEndCheck(actor: check.actor, waits: check.waits + 1)
            default:
                return nil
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
        /// After this long, every actor of the pair counts as at its mark, seconds.
        static let markTimeout: Float = 3

        let host: IdleCoordinator

        func approachMarks(now: Float) {
            for index in host.pairs.indices where !host.pairs[index].isAtMark {
                guard let world = host.world else { return }
                var play = host.pairs[index]
                defer {
                    host.pairs[index] = play
                    for actor in [play.lead, play.partner] {
                        world.holdSynchronizedClips(!play.isAtMark, of: actor)
                    }
                }
                let leadRule = world.synchronizedMark(of: play.lead)
                let partnerRule = world.synchronizedMark(of: play.partner)
                if partnerRule == nil, !play.waitedForMark, play.partnerTookEvent {
                    play.waitedForMark = true
                    continue
                }
                let partnerLeads = leadRule?.leadsPair != true && partnerRule?.leadsPair == true
                let (anchor, mover) = partnerLeads
                    ? (play.partner, play.lead) : (play.lead, play.partner)
                if play.mover != mover {
                    play.mover = mover
                    play.moverStart = mover == play.partner
                        ? play.partnerStart ?? world.pairedActorPose(of: mover)
                        : world.pairedActorPose(of: mover)
                }
                guard
                    let start = play.moverStart, let mark = world.pairedActorPose(of: anchor)
                else { continue }
                let rule = (partnerLeads ? leadRule : partnerRule)
                    ?? BehaviorSynchronizedMark(getToMarkTime: 0, reorientsSupportCharacter: true)
                let seconds = now - play.start
                var pose = PairedAnimationCore.approach(from: start, to: mark, after: seconds, rule)
                if mover == .player {
                    pose = PairedActorPose(feet: pose.feet, heading: mark.heading)
                }
                world.placePairedActor(mover, at: pose)
                play.isAtMark = seconds >= Self.markTimeout
                    || PairedAnimationCore.reachesMark(pose, mark, after: seconds, rule)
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
        for actor in [lead, partner] {
            owner.world?.holdSynchronizedClips(true, of: actor)
        }
        guard owner.world?.raiseIdleEvent(play.event, state: nil, on: lead) == true else {
            owner.world?.holdSynchronizedClips(false, of: lead)
            owner.world?.holdSynchronizedClips(false, of: partner)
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

/// An actor sent `PairEnd`, waiting for its graph to show whether it handled it.
nonisolated struct PairEndCheck: Equatable, Sendable {
    static let maximumWaits = 10

    let actor: ReferenceKey
    var waits = 0
}

extension IdleCoordinator {
    /// Reads each pair's synchronized clips to find the pairs that end now.
    struct PairEnds {
        unowned let owner: IdleCoordinator

        func finished(now: Float) -> [PairedAnimationPlay] {
            var finished: [PairedAnimationPlay] = []
            for index in owner.pairs.indices {
                let play = owner.pairs[index]
                var marks: [ReferenceKey: BehaviorSynchronizedMark] = [:]
                for actor in [play.lead, play.partner] {
                    marks[actor] = owner.world?.synchronizedMark(of: actor)
                }
                let stopped = PairedAnimationCore.clipStopped(in: &owner.pairs[index]) {
                    marks[$0] != nil
                }
                if stopped, [play.lead, play.partner].contains(where: {
                    marks[$0] == nil && play.synchronizedActors.contains($0)
                        && PairedAnimationCore.stoppedEarly(play, stopped: $0)
                }) {
                    owner.world?.cancelKillCam()
                }
                for (actor, mark) in marks {
                    owner.pairs[index].clipProgress[actor] = mark.clipProgress
                }
                if stopped || PairedAnimationCore.hasExpired(owner.pairs[index], now: now) {
                    finished.append(owner.pairs[index])
                }
            }
            return finished
        }
    }
}
