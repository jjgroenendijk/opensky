// Branch scoping of the topics a conversation opens with. A top-level branch
// offers its starting topic; a blocking branch whose starting topic answers is
// the only topic; an exclusive branch the speaker entered acts as blocking.
// Sources and the vanilla counts: docs/skyrim/dialogue/runtime.md.

import Foundation
import OpenSkyConditions
import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

/// Whether a blocking branch supplied the choices of the open conversation.
@MainActor
final class DialogueBlockingOffers {
    var wasMade = false
}

@MainActor
extension DialogueRuntime {
    /// The exclusive branch `speaker` is in, or nil.
    func exclusiveBranch(of speaker: ReferenceKey) -> FormID? {
        store.component(DialogueBranchState.self, for: speaker)?.exclusiveBranch
    }

    /// Whether a conversation may open on `topic`. A topic without a branch is
    /// offered; vanilla has none, so this keeps mod data that leaves BNAM out.
    public func isBranchEntry(_ topic: DialogueTopic) -> Bool {
        guard let id = topic.owningBranch, let branch = dialogue.branch(id) else { return true }
        return branch.flags.contains(.topLevel) && branch.startingTopic == topic.formID
    }

    /// The starting-topic offer of the blocking branch that answers `speaker`, and
    /// that branch. The speaker's exclusive branch goes first. Then the branch of the
    /// highest-priority quest wins, and ties go to the lower branch FormID.
    func blockingOffer(for speaker: ReferenceKey) -> (offer: DialogueTopicOffer, branch: FormID)? {
        var candidates: [DialogueBranch] = []
        if let exclusive = exclusiveBranch(of: speaker).flatMap({ dialogue.branch($0) }) {
            candidates.append(exclusive)
        }
        candidates += dialogue.blockingBranches()
            .filter { isRunning(quest: $0.quest) }
            .sorted { questPriority($0) == questPriority($1)
                ? $0.formID.rawValue < $1.formID.rawValue
                : questPriority($0) > questPriority($1)
            }
        for branch in candidates {
            guard let id = branch.startingTopic, let topic = dialogue.topic(id) else { continue }
            if let offer = selectTopics([topic], speaker: speaker).offers.first {
                return (offer, branch.formID)
            }
        }
        return nil
    }

    /// What a conversation with a blocking greeting offers: the greeting's choice list,
    /// or, without one, the starting topic (<https://ck.uesp.net/wiki/Dialogue_Branch>).
    func blockingChoices(
        _ offer: DialogueTopicOffer,
        speaker: ReferenceKey
    ) -> [DialogueTopicOffer] {
        let links = dialogue.info(offer.info)?.topicLinks ?? []
        let choices = links.isEmpty ? [] : topics(linked: links, speaker: speaker).offers
        return choices.isEmpty ? [offer] : choices
    }

    /// The blocking greeting of `speaker` when it is a Force Goodbye: the speaker says
    /// it and no menu opens.
    public func forcedGoodbye(for speaker: ReferenceKey) -> FormID? {
        guard
            let offer = blockingOffer(for: speaker)?.offer,
            dialogue.info(offer.info)?.flags.contains(.goodbye) == true
        else { return nil }
        return offer.info
    }

    /// The offer a topic gets when branching keeps it out: every response
    /// carries `reason`, and no condition is evaluated.
    func scopedOut(_ topic: DialogueTopic, reason: DialogueRejection) -> DialogueTopicOffer {
        let infos = dialogue.infos(for: topic.formID)
        return DialogueTopicOffer(
            topic: topic.formID,
            info: infos.first?.formID ?? FormID(0),
            considered: infos.map { info in
                DialogueInfoTrace(info: info.formID, outcome: nil, rejection: reason)
            }
        )
    }

    /// A line in the menu puts the speaker in its exclusive branch. A line of any other topic
    /// takes the speaker out, unless a blocking branch made an offer in this conversation.
    func noteBranch(ofSaid info: FormID, speaker: ReferenceKey) {
        let branch = dialogue.topic(ofInfo: info)?.owningBranch.flatMap { dialogue.branch($0) }
        if let branch, branch.flags.contains(.exclusive) {
            store.set(DialogueBranchState(exclusiveBranch: branch.formID), for: speaker)
            blockingOffers.wasMade = false
        } else if !blockingOffers.wasMade {
            leaveExclusiveBranch(speaker)
        }
    }

    private func leaveExclusiveBranch(_ speaker: ReferenceKey) {
        guard exclusiveBranch(of: speaker) != nil else { return }
        store.reset(.dialogueBranch, for: speaker)
    }

    /// Notes whether a blocking branch supplies what `speaker` offers now.
    func noteBlockingOffer(to speaker: ReferenceKey) {
        guard
            let branch = blockingOffer(for: speaker)?.branch,
            dialogue.branch(branch)?.flags.contains(.blocking) == true
        else { return }
        blockingOffers.wasMade = true
    }

    /// The choices are built again, or the conversation ends: a speaker that a blocking
    /// branch spoke for leaves its exclusive branch.
    func endBlockingOffer(to speaker: ReferenceKey) {
        guard blockingOffers.wasMade else { return }
        blockingOffers.wasMade = false
        leaveExclusiveBranch(speaker)
    }

    /// The greeting of `speaker` outside the menu. In an exclusive branch only the starting
    /// topic is tried, so there may be none.
    func greetingOutsideMenu(for speaker: ReferenceKey) -> DialogueTopicOffer? {
        guard let exclusive = exclusiveBranch(of: speaker).flatMap({ dialogue.branch($0) }) else {
            return greeting(for: speaker)
        }
        let start = exclusive.startingTopic.flatMap { dialogue.topic($0) }
        return selectTopics(start.map { [$0] } ?? [], speaker: speaker).offers.first
    }

    /// Whether talking to `speaker` again on `info` runs on the exclusive greeting
    /// timer: the speaker is in an exclusive branch, or `info` greets from a blocking
    /// or exclusive branch.
    public func usesExclusiveGreetingTimer(_ info: FormID, speaker: ReferenceKey) -> Bool {
        if exclusiveBranch(of: speaker) != nil {
            return true
        }
        guard
            let branch = dialogue.topic(ofInfo: info)?.owningBranch
                .flatMap({ dialogue.branch($0) })
        else { return false }
        return !branch.flags.isDisjoint(with: [.blocking, .exclusive])
    }

    private func questPriority(_ branch: DialogueBranch) -> UInt8 {
        branch.quest.flatMap { questStates.quest($0)?.priority } ?? 0
    }
}
