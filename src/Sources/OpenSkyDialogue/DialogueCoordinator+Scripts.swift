// When the end script of a response of the menu runs: after its last part, and after the voice
// when the menu closed before (docs/skyrim/dialogue/response-scripts.md).

import OpenSkyDialogueInterface
public import OpenSkyFormatsESM

/// A response of the menu whose end script has not run.
nonisolated struct OpenResponse: Equatable {
    let info: FormID
    let speaker: ReferenceKey
}

extension DialogueCoordinator {
    /// The last part of the response ended: its end script runs, once. True while the script is
    /// not over, and the menu picks no topics until then.
    public func waitsForEndScript() -> Bool {
        if let open = openResponse {
            openResponse = nil
            endedResponse = open.info
            runtime?.runScript(.end, of: open.info, speaker: open.speaker)
        }
        return endedResponse.map { runtime?.isEndScriptRunning($0) == true } ?? false
    }

    /// The voice of a response the menu closed in is cut, or was silent. Its end script runs,
    /// unless more than one part was left.
    public func voiceCut(of speaker: ReferenceKey, partsLeft: Int) {
        guard partsLeft <= 1 else {
            unheardResponse = nil
            return
        }
        runUnheardScript(of: speaker)
    }

    /// The end script that waited for the voice runs, and the countdown is 5 seconds again.
    func runUnheardScript(of speaker: ReferenceKey) {
        guard let open = unheardResponse, open.speaker == speaker else { return }
        unheardResponse = nil
        runtime?.runScript(.end, of: open.info, speaker: speaker)
        dialogueMode.staysAfterDialogue(speaker, time: Self.staySeconds)
    }
}
