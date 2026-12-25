// Choosing a response: its said-state, its two scripts, and the topics it leads to
// (docs/skyrim/dialogue/response-scripts.md). Said-state is written first, so a script sees
// its line as said. A script reaches quest state only through Papyrus natives, on a later tick.

import Foundation
public import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

@MainActor
extension DialogueRuntime {
    private struct Response {
        let info: TopicInfo
        let key: ReferenceKey
    }

    private struct ScriptRun {
        var functions: [String] = []
        var unrun = 0
    }

    /// Applies a response that is said without a sound: records it as said, runs both of its
    /// scripts, and returns the topics it leads to. A line that is heard uses `pick`.
    /// - Parameter speaker: the actor the follow-up selection is evaluated against.
    /// - Throws: `DialogueError.unknownInfo` or `DialogueError.unresolvedInfoKey`;
    ///   nothing is written then.
    @discardableResult
    public func choose(_ id: FormID, speaker: ReferenceKey) throws -> DialogueChoice {
        let response = try declared(id)
        let begin = start(response, speaker: speaker)
        let end = run(.end, of: response, speaker: speaker)
        return DialogueChoice(
            next: topics(linked: response.info.topicLinks, speaker: speaker),
            endsConversation: response.info.flags.contains(.goodbye),
            dispatchedFragments: begin.functions + end.functions,
            unrunFragmentCount: begin.unrun + end.unrun
        )
    }

    /// Records a response as said for a line outside the menu. Its scripts run with its voice
    /// (docs/skyrim/dialogue/response-scripts.md#outside-the-menu).
    public func pick(_ id: FormID, speaker: ReferenceKey) throws {
        try record(declared(id), speaker: speaker)
    }

    /// Runs one script of a response that `pick` or `chooseInMenu` recorded. The end script
    /// comes with the time the line was said, which is written again.
    public func runScript(
        _ phase: TopicInfoFragmentPhase, of id: FormID, speaker: ReferenceKey
    ) {
        guard let response = attempt({ try declared(id) }) else { return }
        if
            phase == .end, !response.info.flags.contains(.infoRefusal),
            let day = saidDay(of: response.info)
        {
            store.set(saidState(of: id).heard(by: speaker, onDay: day), for: response.key)
        }
        _ = run(phase, of: response, speaker: speaker)
    }

    /// A choice of the dialogue menu, which runs only the begin script. Only a choice in the
    /// menu moves the speaker in or out of an exclusive branch and marks the response in its
    /// topic's round of "do all before repeating", both before the follow-up topics are picked.
    @discardableResult
    func chooseInMenu(_ id: FormID, speaker: ReferenceKey) throws -> DialogueChoice {
        let response = try declared(id)
        rounds.mark(response.key, true)
        if !response.info.flags.contains(.infoRefusal) {
            noteBranch(ofSaid: id, speaker: speaker)
        }
        let begin = start(response, speaker: speaker)
        return DialogueChoice(
            next: topics(linked: response.info.topicLinks, speaker: speaker),
            endsConversation: response.info.flags.contains(.goodbye),
            dispatchedFragments: begin.functions,
            unrunFragmentCount: begin.unrun
        )
    }

    /// Whether the end script of the response is not over yet.
    func isEndScriptRunning(_ id: FormID) -> Bool {
        guard let fragments, let response = attempt({ try declared(id) }) else { return false }
        return fragments.isTopicInfoFragmentRunning(
            of: response.info, key: response.key, phase: .end
        )
    }

    private func declared(_ id: FormID) throws -> Response {
        guard let info = dialogue.info(id) else {
            throw DialogueError.unknownInfo(id)
        }
        guard let key = dialogue.key(forInfo: id) else {
            throw DialogueError.unresolvedInfoKey(id)
        }
        return Response(info: info, key: key)
    }

    /// Say Once needs the speaker even without a clock; a reset time needs the day.
    private func saidDay(of info: TopicInfo) -> Double? {
        info.flags.contains(.sayOnce) ? currentDay ?? 0
            : info.resetHours > 0 ? currentDay : nil
    }

    /// A refusal is not marked as said, so it stays on offer.
    private func record(_ response: Response, speaker: ReferenceKey) {
        let info = response.info
        guard !info.flags.contains(.infoRefusal) else { return }
        store.set(
            saidState(of: info.formID).said(by: speaker, onDay: saidDay(of: info)),
            for: response.key
        )
    }

    private func start(_ response: Response, speaker: ReferenceKey) -> ScriptRun {
        record(response, speaker: speaker)
        return run(.begin, of: response, speaker: speaker)
    }

    private func run(
        _ phase: TopicInfoFragmentPhase, of response: Response, speaker: ReferenceKey
    ) -> ScriptRun {
        guard response.info.script.infoFragments?.fragment(phase) != nil else {
            return ScriptRun()
        }
        guard let fragments else { return ScriptRun(unrun: 1) }
        let quest = dialogue.topic(ofInfo: response.info.formID)?.owningQuest
            .flatMap { ReferenceKey.resolve($0, using: dialogue.resolver) }
        let names = fragments.runTopicInfoFragments(
            of: response.info, key: response.key, phase: phase,
            context: TopicInfoFragmentContext(speaker: speaker, quest: quest)
        )
        return ScriptRun(functions: names, unrun: names.isEmpty ? 1 : 0)
    }
}
