// `ADIA`: the social timer, the partner search, and the walk to the partner once a
// quest answers with a scene. docs/skyrim/dialogue/random-conversations.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import simd

nonisolated extension SocialEventCore {
    /// Each free speaker whose timer ran out takes the first valid partner in the order the
    /// actors were loaded. No chance is rolled. A try with no partner is made again next pass.
    static func conversations(
        _ frame: SocialFrame, settings: SocialSettings, elapsed: Double, state: inout SocialState
    ) -> [SocialEventCommand] {
        let actors = Dictionary(frame.actors.map { ($0.key, $0) }) { first, _ in first }
        let search = PartnerSearch(
            frame: frame, actors: actors, settings: settings, elapsed: elapsed
        )
        var commands: [SocialEventCommand] = []
        for speaker in state.order.compactMap({ actors[$0] }) where !speaker.isInScene {
            let left = (state.socialTimers[speaker.key] ?? 0) - elapsed
            state.socialTimers[speaker.key] = left
            guard
                left <= 0, canStart(speaker, frame: frame, state: state),
                let partner = partner(of: speaker, search: search, state: &state)
            else { continue }
            state.conversations.append(SocialConversation(
                speaker: speaker.key, partner: partner, startedAt: frame.now
            ))
            state.recentPartners[speaker.key, default: []].insert(partner)
            state.recentPartners[partner, default: []].insert(speaker.key)
            commands.append(.reportStoryEvent(event("ADIA", speaker.key, partner)))
        }
        return commands
    }

    /// What one search for a partner reads.
    struct PartnerSearch {
        let frame: SocialFrame
        let actors: [ReferenceKey: SocialActor]
        let settings: SocialSettings
        let elapsed: Double
    }

    /// The first valid partner. The time until the speaker forgets its recent partners goes
    /// down once for each candidate.
    private static func partner(
        of speaker: SocialActor, search: PartnerSearch, state: inout SocialState
    ) -> ReferenceKey? {
        for key in state.order where key != speaker.key {
            guard let other = search.actors[key] else { continue }
            countDownRecent(speaker.key, elapsed: search.elapsed, state: &state)
            if
                state.recentPartners[speaker.key]?.contains(key) != true,
                canStart(other, frame: search.frame, state: state),
                isNear(other, speaker, frame: search.frame, settings: search.settings)
            {
                return key
            }
        }
        return nil
    }

    /// The tests both actors of a pair must pass
    /// (docs/skyrim/dialogue/random-conversations.md#random-conversations-adia).
    static func canStart(_ actor: SocialActor, frame: SocialFrame, state: SocialState) -> Bool {
        guard
            actor.isFree, actor.allowsConversation, !state.isBusy(actor.key),
            actor.posture != .sleeping, !actor.isChangingSeat,
            !frame.speakers.contains(actor.key), !frame.talksWithPlayer.contains(actor.key),
            let player = frame.player
        else { return false }
        return simd_distance(actor.feet, player) <= SocialLimits.playerDistance
    }

    /// A sandboxing speaker talks to someone inside its sandbox place; any other speaker to
    /// someone inside the social radius.
    static func isNear(
        _ partner: SocialActor, _ speaker: SocialActor, frame: SocialFrame, settings: SocialSettings
    ) -> Bool {
        if let place = speaker.talkPlace {
            return place.contains(partner.feet)
        }
        let radius = frame.isInterior ? settings.interiorRadius : settings.radius
        guard simd_distance(partner.feet, speaker.feet) <= radius else { return false }
        return !frame.isInterior || abs(partner.feet.z - speaker.feet.z) < SocialLimits
            .interiorHeight
    }

    /// The recent list empties after 120 s.
    static func countDownRecent(_ key: ReferenceKey, elapsed: Double, state: inout SocialState) {
        let left = (state.recentTimers[key] ?? SocialLimits.recentPartnerSeconds) - elapsed
        if left <= 0 {
            state.recentPartners[key] = nil
            state.recentTimers[key] = SocialLimits.recentPartnerSeconds
        } else {
            state.recentTimers[key] = left
        }
    }

    /// Moves each conversation on. A quest answers by putting the speaker in a scene; a
    /// pair too far apart then walks together, and the conversation ends with the scene.
    static func progress(
        _ frame: SocialFrame,
        settings: SocialSettings,
        state: inout SocialState,
        canSee: (SocialActor, SocialActor) -> Bool
    ) -> [SocialEventCommand] {
        let loaded = Dictionary(frame.actors.map { ($0.key, $0) }) { first, _ in first }
        var commands: [SocialEventCommand] = []
        var kept: [SocialConversation] = []
        for var talk in state.conversations {
            let update = TalkUpdate(
                loaded: loaded, absent: frame.absentPartners, now: frame.now,
                settings: settings, meetsForScene: state.sceneMeetings.contains(talk.speaker)
            )
            if let next = step(&talk, update: update, canSee: canSee) {
                commands += next
                kept.append(talk)
            } else {
                commands += end(talk, settings: settings, state: &state)
            }
        }
        state.conversations = kept
        state.sceneMeetings.formIntersection(kept.map(\.speaker))
        return commands
    }

    /// What one conversation reads in one pass.
    private struct TalkUpdate {
        let loaded: [ReferenceKey: SocialActor]
        let absent: [ReferenceKey: SIMD3<Float>]
        let now: Double
        let settings: SocialSettings
        /// A scene that has not begun asked the pair to meet.
        let meetsForScene: Bool

        /// The actor, or where it stands when it has no loaded body.
        func actor(_ key: ReferenceKey) -> SocialActor? {
            loaded[key] ?? absent[key].map { SocialActor(key: key, feet: $0, interruptFlags: nil) }
        }
    }

    /// Nil when the conversation ends.
    private static func step(
        _ talk: inout SocialConversation, update: TalkUpdate,
        canSee: (SocialActor, SocialActor) -> Bool
    ) -> [SocialEventCommand]? {
        guard
            let speaker = update.actor(talk.speaker), let partner = update.actor(talk.partner),
            !speaker.isDead, !partner.isDead
        else { return nil }
        let hasPartner = update.loaded[talk.partner] != nil
        let hasSpeaker = update.loaded[talk.speaker] != nil
        let trigger = triggerDistance(speaker, partner, settings: update.settings) {
            hasPartner && hasSpeaker && canSee($0, $1)
        }
        let inScene = speaker.isInScene || update.meetsForScene
        guard hasSpeaker else {
            // Nothing moves a walker with no loaded body, so the scene waits for the distance.
            talk.phase = hasArrived(speaker, partner, trigger: trigger) ? .talking : talk.phase
            return []
        }
        guard hasPartner else {
            return !inScene || speaker.isInCombat
                ? nil : walkToAbsent(&talk, pair: (speaker, partner), trigger: trigger)
        }
        switch talk.phase {
        case .waitingForAnswer:
            guard !inScene else {
                return answer(&talk, pair: (speaker, partner), trigger: trigger)
            }
            return update.now - talk.startedAt < talk.answerSeconds ? [] : nil
        case .approaching:
            return speaker.isInCombat || !inScene
                ? nil : approach(&talk, pair: (speaker, partner), trigger: trigger)
        case .talking:
            return inScene || partner.isInScene
                ? walkLastSteps(&talk, pair: (speaker, partner)) : nil
        }
    }

    private static func approach(
        _ talk: inout SocialConversation, pair: (speaker: SocialActor, partner: SocialActor),
        trigger: Float
    ) -> [SocialEventCommand] {
        let (speaker, partner) = pair
        if hasMet(talk, speaker, partner, trigger: trigger) {
            talk.phase = .talking
            return face(speaker, partner) + walkLastSteps(&talk, pair: pair)
        }
        return walk(&talk, speaker: speaker, partner: partner)
    }

    /// A speaker whose walk ends near the partner has met it from `trigger` on, while it
    /// still walks.
    private static func hasMet(
        _ talk: SocialConversation, _ speaker: SocialActor, _ partner: SocialActor,
        trigger: Float
    ) -> Bool {
        let endsNear = talk.goal.map {
            simd_distance($0, partner.feet) <= SocialLimits.repathDistance
        } ?? false
        return hasArrived(speaker, partner, trigger: trigger)
            || (endsNear && simd_distance(speaker.feet, partner.feet) < trigger)
    }

    /// The walk of a pair that has met goes on to the stop distance. A speaker that stops
    /// then turns to its partner.
    private static func walkLastSteps(
        _ talk: inout SocialConversation, pair: (speaker: SocialActor, partner: SocialActor)
    ) -> [SocialEventCommand] {
        let (speaker, partner) = pair
        guard talk.goal != nil else { return [] }
        let isNear = simd_distance(speaker.feet, partner.feet) <= stopDistance(speaker, partner)
        guard isNear || !speaker.isMoving else { return [] }
        talk.goal = nil
        return [.stopWalking(speaker.key), .face(speaker.key, toward: partner.feet)]
    }

    /// The walk ended at its stop distance, or the speaker stands still within `trigger`.
    private static func hasArrived(
        _ speaker: SocialActor, _ partner: SocialActor, trigger: Float
    ) -> Bool {
        let distance = simd_distance(speaker.feet, partner.feet)
        return distance <= stopDistance(speaker, partner)
            || (!speaker.isMoving && distance <= trigger)
    }

    /// The quest answered: the partner holds, and the speaker walks over when the pair
    /// stands further apart than `trigger`, or while the speaker still moves.
    private static func answer(
        _ talk: inout SocialConversation, pair: (speaker: SocialActor, partner: SocialActor),
        trigger: Float
    ) -> [SocialEventCommand] {
        var commands: [SocialEventCommand] = [.hold(pair.partner.key)]
        guard !hasArrived(pair.speaker, pair.partner, trigger: trigger) else {
            talk.phase = .talking
            return commands + face(pair.speaker, pair.partner)
        }
        talk.phase = .approaching
        if pair.speaker.posture != .standing {
            commands.append(.standUp(pair.speaker.key))
        }
        return commands + walk(&talk, speaker: pair.speaker, partner: pair.partner)
    }

    /// `iAISocialDistanceToTriggerEvent`, raised to 500 units when the speaker sees the
    /// partner or both sit or sleep, plus 20 when their heights differ by more than 20.
    static func triggerDistance(
        _ speaker: SocialActor, _ partner: SocialActor, settings: SocialSettings,
        canSee: (SocialActor, SocialActor) -> Bool
    ) -> Float {
        let bothRest = speaker.posture != .standing && partner.posture != .standing
        let base = bothRest || canSee(speaker, partner)
            ? max(settings.triggerDistance, SocialLimits.seenTriggerDistance)
            : settings.triggerDistance
        return base + heightAllowance(speaker, partner)
    }

    /// The story manager's walk for a pair's `ADIA` ended. With no quest the pair ends
    /// at once and the speaker rolls a new timer; with a quest both roll new timers.
    /// A package's request keeps its own wait.
    static func answer(
        pair: (speaker: ReferenceKey, partner: ReferenceKey), started: Bool,
        settings: SocialSettings, state: inout SocialState
    ) {
        let (speaker, partner) = pair
        guard
            let index = state.conversations.firstIndex(where: {
                $0.speaker == speaker && $0.partner == partner && $0.phase == .waitingForAnswer
            })
        else { return }
        if started {
            state.socialTimers[speaker] = rollTimer(settings, &state.random)
            state.socialTimers[partner] = rollTimer(settings, &state.random)
            if !state.conversations[index].isPackageRequest {
                state.askers.insert(speaker)
            }
        } else if !state.conversations[index].isPackageRequest {
            state.conversations.remove(at: index)
            state.socialTimers[speaker] = rollTimer(settings, &state.random)
        }
    }

    /// 170 units, and 20 more when the pair's heights differ by more than 20.
    static func stopDistance(_ speaker: SocialActor, _ partner: SocialActor) -> Float {
        SocialLimits.stopDistance + heightAllowance(speaker, partner)
    }

    private static func heightAllowance(_ speaker: SocialActor, _ partner: SocialActor) -> Float {
        abs(speaker.feet.z - partner.feet.z) > SocialLimits.heightAllowance
            ? SocialLimits.heightAllowance : 0
    }

    /// The walk to a partner with no loaded body, asked once, and met by the same distance.
    private static func walkToAbsent(
        _ talk: inout SocialConversation, pair: (speaker: SocialActor, partner: SocialActor),
        trigger: Float
    ) -> [SocialEventCommand] {
        let (speaker, partner) = pair
        guard talk.phase != .talking else { return walkLastSteps(&talk, pair: pair) }
        if hasMet(talk, speaker, partner, trigger: trigger) {
            talk.phase = .talking
            return walkLastSteps(&talk, pair: pair)
        }
        let stands = speaker.posture == .standing || talk.phase == .approaching
        talk.phase = .approaching
        return (stands ? [] : [.standUp(speaker.key)])
            + walk(&talk, speaker: speaker, partner: partner)
    }

    /// Asks for the walk once the speaker has left its seat, and again only when the partner is
    /// more than 100 units from the goal.
    private static func walk(
        _ talk: inout SocialConversation, speaker: SocialActor, partner: SocialActor
    ) -> [SocialEventCommand] {
        guard speaker.posture == .standing, !speaker.isChangingSeat else { return [] }
        if let goal = talk.goal, simd_distance(goal, partner.feet) <= SocialLimits.repathDistance {
            return []
        }
        talk.goal = partner.feet
        return [.walk(speaker.key, to: partner.feet)]
    }

    /// Each looks at the other, and one that stands still turns its body too.
    private static func face(
        _ speaker: SocialActor, _ partner: SocialActor
    ) -> [SocialEventCommand] {
        [(speaker, partner), (partner, speaker)].flatMap { actor, other in
            let turns = actor.posture == .standing && !actor.isMoving
            return [SocialEventCommand.look(actor.key, at: other.key)]
                + (turns ? [.face(actor.key, toward: other.feet)] : [])
        }
    }

    /// Lets both go. A pair whose quest never answered rolls new timers.
    static func end(
        _ talk: SocialConversation, settings: SocialSettings, state: inout SocialState
    ) -> [SocialEventCommand] {
        state.askers.remove(talk.speaker)
        switch talk.phase {
        case .waitingForAnswer:
            state.socialTimers[talk.speaker] = rollTimer(settings, &state.random)
            return []
        case .approaching:
            return [.stopWalking(talk.speaker), .release(talk.partner)]
        case .talking:
            let walk: [SocialEventCommand] = talk.goal == nil ? [] : [.stopWalking(talk.speaker)]
            return walk + [
                .release(talk.partner), .look(talk.speaker, at: nil), .look(talk.partner, at: nil)
            ]
        }
    }
}
