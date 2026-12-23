// The marks of "do all before repeating" (docs/skyrim/dialogue/runtime.md#do-all-before-repeating).

import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData

/// Which responses were picked in the present round of their topic. The marks live as long as
/// the game runs: a load does not clear them, and a save does not hold them.
@MainActor
public final class DialogueRounds {
    /// The marks that differ from the record's own.
    private var marks: [ReferenceKey: Bool] = [:]

    public init() {}

    func isMarked(_ key: ReferenceKey, _ info: TopicInfo?) -> Bool {
        marks[key] ?? (info?.flags.contains(.startsMarkedInRound) == true)
    }

    func mark(_ key: ReferenceKey, _ isMarked: Bool) {
        marks[key] = isMarked
    }
}

extension DialogueRuntime {
    /// "Do all before repeating": Random responses marked in this round are set aside.
    /// When none is left, the round starts again with all of them.
    func unusedInRound(_ stack: [Int], in traces: inout [DialogueInfoTrace]) -> [Int] {
        let used = stack.filter { index in
            let info = traces[index].info
            return dialogue.key(forInfo: info)
                .map { rounds.isMarked($0, dialogue.info(info)) } ?? false
        }
        guard !used.isEmpty else { return stack }
        guard used.count < stack.count else {
            for key in stack.compactMap({ dialogue.key(forInfo: traces[$0].info) }) {
                rounds.mark(key, false)
            }
            return stack
        }
        for index in used {
            let trace = traces[index]
            traces[index] = DialogueInfoTrace(
                info: trace.info, outcome: trace.outcome, rejection: .lostRandomPick
            )
        }
        return stack.filter { !used.contains($0) }
    }
}
