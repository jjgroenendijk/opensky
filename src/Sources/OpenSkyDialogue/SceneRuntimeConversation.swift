// Conversation scenes: a scene of a quest that starts from the actor dialogue event.
// One plays at a time, and it begins only when its two partners can meet.
// See docs/skyrim/dialogue/conversation-scenes.md.

import Foundation
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyWorldState

@MainActor
extension SceneRuntime {
    /// `fAIWalkAwayTimerForConversation`: a conversation scene waits this long after its
    /// last phase before it ends (docs/skyrim/dialogue/speech-timers.md).
    static let walkAwaySeconds: Double = 2
    /// The gap a waiting conversation gets when another scene holds one of its partners.
    static let busyPartnerGap: Double = 1

    /// The conversation scene that has begun, other than `scene`.
    func playingConversation(except scene: FormID) -> CatalogScene? {
        playingScenes().first { other in
            other.isConversation && other.formID != scene
                && store.component(SceneRuntimeState.self, for: other.key)?.holdsActors == true
        }
    }
}

@MainActor
extension SceneRuntime.Playback {
    private var partners: [ReferenceKey] {
        runtime.filledActors(of: entry).prefix(2).map(\.reference)
    }

    /// False while a conversation scene must wait for its turn, or when its pair may no
    /// longer talk, which ends it. Every other scene may always begin.
    mutating func conversationMayBegin() -> Bool {
        guard entry.isConversation, !state.isForced else { return true }
        guard !endsForDeathFlag() else { return false }
        let partners = partners
        let lines = runtime.pendingLines
        guard
            partners.count == 2,
            runtime.playingConversation(except: entry.formID) == nil,
            lines.countConversationGap()
        else {
            noteWait(.waitingForConversation)
            return false
        }
        guard partners.allSatisfy({ runtime.holder(of: $0, except: entry.formID) == nil }) else {
            lines.conversationGap = SceneRuntime.busyPartnerGap
            noteWait(.waitingForConversation)
            return false
        }
        guard mayStillTalk(partners[0], partners[1]) else {
            end(.stopped)
            return false
        }
        return true
    }

    /// Before its start only the "end on death" flag of an actor counts. A dead partner
    /// without the flag fails the pair's check once the gap is over.
    private mutating func endsForDeathFlag() -> Bool {
        let ends = runtime.filledActors(of: entry).contains { actor, reference in
            actor.behavior.contains(.deathEnd) && !actor.behavior.contains(.deathPause)
                && runtime.host?.sceneActorStatus(reference).contains(.dead) == true
        }
        if ends {
            end(.actorBehavior)
        }
        return ends
    }

    private mutating func endsForDeadPartner(_ partners: [ReferenceKey]) -> Bool {
        let isDead = partners.contains {
            runtime.host?.sceneActorStatus($0).contains(.dead) == true
        }
        if isDead {
            end(.actorBehavior)
        }
        return isDead
    }

    /// The game's check on a waiting pair once its turn has come. False ends the scene, and
    /// with it the quest.
    private func mayStillTalk(_ speaker: ReferenceKey, _ partner: ReferenceKey) -> Bool {
        guard let host = runtime.host else { return true }
        let blocksSpeaker: SceneActorStatus = [
            .dead, .inPlayerDialogue, .farFromPlayer, .talkForbidden
        ]
        let blocksPartner: SceneActorStatus = [
            .dead, .inCombat, .talkForbidden, .changingSeat
        ]
        return host.hasLoadedBody(speaker)
            && host.sceneActorStatus(speaker).isDisjoint(with: blocksSpeaker)
            && host.sceneActorStatus(partner).isDisjoint(with: blocksPartner)
    }

    /// Draws the gap and asks the first partner to walk to the second, in the frame the
    /// scene takes them.
    mutating func beginConversation() {
        guard entry.isConversation, state.stage == .held else { return }
        let gap = Double(runtime.loopPause(runtime.conversationGap))
        runtime.pendingLines.conversationGap = max(gap, 0)
        guard let host = runtime.host else { return }
        runtime.pendingLines.partnerPackages[entry.formID] = packages(host)
        if !partnersMet() {
            note(.waitingForPartners)
        }
    }

    /// False while one partner still walks to the other, for as long as it takes. A partner
    /// that dies or gets another package ends the scene.
    mutating func pairIsReady() -> Bool {
        guard entry.isConversation, let host = runtime.host else { return true }
        guard !endsForDeadPartner(partners) else { return false }
        let now = packages(host)
        let before = runtime.pendingLines.partnerPackages[entry.formID] ?? now
        guard now == before else {
            end(.stopped)
            return false
        }
        runtime.pendingLines.partnerPackages[entry.formID] = now
        return partnersMet()
    }

    private func packages(_ host: any SceneHost) -> [FormID?] {
        partners.map(host.currentPackage)
    }

    /// The walk test. Only it lifts the pause of a conversation scene.
    func partnersMet() -> Bool {
        guard entry.isConversation, let host = runtime.host else { return true }
        let partners = partners
        return partners.count == 2 && host.conversationPartnersMeet(partners[0], partners[1])
    }

    /// False while a conversation scene that passed its last phase still waits to let
    /// its speakers go. Every other scene goes on at once.
    mutating func walkAwayDone() -> Bool {
        guard entry.isConversation, state.holdsActors else { return true }
        guard let since = state.walkAwayAt else {
            state.walkAwayAt = runtime.now
            return false
        }
        return runtime.now - since >= SceneRuntime.walkAwaySeconds
    }

    /// The end of a conversation scene ends the gap too, so the next pair starts at once.
    func endConversation() {
        guard entry.isConversation else { return }
        runtime.pendingLines.conversationGap = 0
    }
}
