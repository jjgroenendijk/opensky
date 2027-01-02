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

    public func startPair(_ event: String, lead: ReferenceKey, partner: ReferenceKey) -> Bool {
        guard let now = world?.idleAnimationTime else { return false }
        var play = PairedAnimationPlay(
            lead: lead, partner: partner, idle: event, event: event, start: now
        )
        play.isRide = true
        return PairedStart(owner: self).fire(play, trace: []).seconds > 0
    }

    /// Moves each pair's mover toward its mark, and holds the synchronized clips until
    /// it stands there. A partner whose graph shows no synchronized clip one update
    /// after the start stands on the mark at once.
    func approachMarks(now: Float, actors: [ReferenceKey: IdleActorPresence] = [:]) {
        PairedApproach(host: self).approachMarks(now: now, actors: actors)
    }

    /// Ends each pair whose first synchronized clip stopped; a pair has no time limit. A
    /// clip that stops early with the player in the pair cancels the kill cam.
    func endFinishedPairs(now: Float, actors: [ReferenceKey: IdleActorPresence] = [:]) {
        for play in PairEnds(owner: self).finished(now: now) {
            finishPair(play, actors: actors)
        }
    }

    /// Each actor gets `PairEnd`; one whose graph does not take it gets `PairedStop` in the
    /// same update, while nobody of the pair is dead. See
    /// docs/skyrim/animation/paired-animations.md#ending-a-pair.
    func finishPair(_ play: PairedAnimationPlay, actors: [ReferenceKey: IdleActorPresence]) {
        endPairs(involving: play.lead)
        for actor in [play.lead, play.partner] {
            world?.holdSynchronizedClips(false, of: actor)
            world?.endPairedTilt(of: actor)
        }
        let anyDead = [play.lead, play.partner].contains { actors[$0]?.isDead == true }
        for actor in [play.lead, play.partner] {
            let takes = world?.idleEventWouldBeTaken(PairedAnimationCore.pairEnd, on: actor) == true
            let sent = world?.raiseIdleEvent(
                PairedAnimationCore.pairEnd, state: nil, on: actor
            ) == true
            if !anyDead, !(sent && takes) {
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
        /// This long after the last actor joined, on the real-time clock, every actor of the
        /// pair counts as at its mark, seconds.
        static let markTimeout: Float = 3

        let host: IdleCoordinator

        func approachMarks(now: Float, actors: [ReferenceKey: IdleActorPresence]) {
            for play in host.pairs where play.isAtMark && !play.isRide {
                followRoots(of: play, actors: actors)
            }
            for index in host.pairs.indices where !host.pairs[index].isAtMark {
                guard let world = host.world else { return }
                var play = host.pairs[index]
                defer {
                    host.pairs[index] = play
                    for actor in [play.lead, play.partner] {
                        world.holdSynchronizedClips(!play.isAtMark, of: actor)
                    }
                }
                guard !play.isRide else {
                    play.isAtMark = true
                    continue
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
                    play.marks = [:]
                    play.moverStart = mover == play.partner
                        ? play.partnerStart ?? world.pairedActorPose(of: mover)
                        : world.pairedActorPose(of: mover)
                }
                let seconds = now - play.start
                let waited = play.joinedRealSeconds
                    .flatMap { joined in world.idleRealSeconds.map { Float($0 - joined) } }
                    ?? seconds
                let rules = partnerLeads ? (partnerRule, leadRule) : (leadRule, partnerRule)
                let isLoading = rules.0?.isReady == false || rules.1?.isReady == false
                guard !isLoading || waited >= Self.markTimeout else { continue }
                if play.marks.isEmpty, let lead = world.pairedActorPose(of: anchor) {
                    play.marks[anchor] = lead
                    play.marks[mover] = PairedAnimationCore.mark(
                        lead: lead, leadStart: rules.0?.start, ownStart: rules.1?.start
                    )
                }
                guard let start = play.moverStart, let mark = play.marks[mover] else { continue }
                let rule = rules.1
                    ?? BehaviorSynchronizedMark(getToMarkTime: 0, reorientsSupportCharacter: true)
                var pose = PairedAnimationCore.approach(from: start, to: mark, after: seconds, rule)
                if mover == .player {
                    pose = PairedActorPose(feet: pose.feet, heading: mark.heading)
                }
                world.placePairedActor(mover, at: PairedAnimationCore.placedPose(
                    pose, current: world.pairedActorPose(of: mover),
                    isPlacedWhole: actors[mover]?.isDead == true
                ))
                play.isAtMark = waited >= Self.markTimeout
                    || PairedAnimationCore.reachesMark(pose, mark, after: seconds, rule)
            }
        }

        /// Moves each actor whose clip carries it with the clip's root track.
        private func followRoots(
            of play: PairedAnimationPlay, actors: [ReferenceKey: IdleActorPresence]
        ) {
            guard let world = host.world else { return }
            for actor in [play.lead, play.partner] {
                guard
                    let clip = world.synchronizedMark(of: actor), clip.movesActor, clip.isReady,
                    let mark = play.marks[actor]
                else { continue }
                world.placePairedActor(actor, at: PairedAnimationCore.placedPose(
                    PairedAnimationCore.place(on: mark, of: clip),
                    current: world.pairedActorPose(of: actor),
                    isPlacedWhole: actors[actor]?.isDead == true
                ))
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
        guard play.isRide || hasRoom(play) else {
            return owner.record(IdleReport(
                actor: lead, source: IdleCoordinator.pairedSource, trace: trace, chosen: play.idle,
                plan: nil, seconds: 0, failure: "no room for the pair"
            ))
        }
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
        // Both actors join in this frame, so the last joiner's clock starts now.
        started.joinedRealSeconds = owner.world?.idleRealSeconds
        started.partnerTookEvent = owner.world?.raiseIdleEvent(
            partnerEvent,
            state: nil,
            on: partner
        )
            == true
        owner.pairs.append(started)
        owner.startKillMoveHolds(started)
        return owner.record(IdleReport(
            actor: lead, source: IdleCoordinator.pairedSource, trace: trace, chosen: play.idle,
            plan: nil,
            seconds: .infinity,
            failure: started.partnerTookEvent
                ? nil : "the partner's graph did not take \(partnerEvent)"
        ))
    }
}

extension IdleCoordinator.PairedStart {
    /// The test for room, before any actor gets its event
    /// (docs/skyrim/animation/paired-animations.md#the-test-for-room).
    private func hasRoom(_ play: PairedAnimationPlay) -> Bool {
        guard
            let world = owner.world,
            let own = world.pairedHalf(onEvent: play.event, of: play.lead),
            let other = world.pairedHalf(
                onEvent: PairedAnimationCore.partnerEvent(of: play.event), of: play.partner
            )
        else { return true }
        let partnerLeads = !own.leadsPair && other.leadsPair
        let (anchor, mover) = partnerLeads
            ? (play.partner, play.lead) : (play.lead, play.partner)
        let (still, moving) = partnerLeads ? (other, own) : (own, other)
        guard
            !still.movesActor, !moving.movesActor,
            let lead = world.pairedActorPose(of: anchor)
        else { return true }
        return world.hasRoom(for: mover, at: PairedAnimationCore.mark(
            lead: lead, leadStart: still.start, ownStart: moving.start
        ))
    }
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
                if stopped {
                    finished.append(owner.pairs[index])
                }
            }
            return finished
        }
    }
}
