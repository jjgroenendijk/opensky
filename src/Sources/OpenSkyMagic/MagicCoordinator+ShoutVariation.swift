// The word count of a shout in progress, which `GetCurrentShoutVariation` reads.
// See docs/skyrim/scripting/condition-functions-states.md#shouts-and-hand-items.

import OpenSkyFormatsESM
import OpenSkyGameData

extension MagicCoordinator.ShoutVoice {
    /// 0, 1, or 2 for the first, second, and third word. Nil with no shout in progress.
    func variation(of actor: ReferenceKey) -> Int? {
        let state = coordinator.shoutState
        guard actor == .player else {
            return state.npcVoices[actor].flatMap { $0.isInterrupted ? nil : $0.words - 1 }
        }
        if let shout = state.voicedShout.flatMap({ coordinator.shouts[$0] }) {
            return voicedWords(of: shout).map { $0 - 1 }
        }
        return state.firedWords.map { $0 - 1 }
    }

    /// The words the player's hold has reached. Nil while the machine is idle.
    func voicedWords(of shout: ResolvedShout) -> Int? {
        switch coordinator.shoutMachine.phase {
        case .idle: nil
        case let .exhaling(count, _): count
        case let .inhaling(held): ShoutCore.words(
                held: held, unlocked: unlockedWordCount(of: shout),
                settings: coordinator.rules.shouts
            )
        }
    }
}

extension MagicCoordinator.ShoutState {
    /// The player's shout lasts after its spell until its breath is over and the graph's
    /// `IsShouting` is false, or until the timeout from its start.
    mutating func ageFiredShout(by step: Float, isShouting: Bool?, timeout: Float) {
        guard let age = playerShoutAge else { return }
        playerShoutAge = age + step
        guard firedWords != nil else { return }
        let isBreathing = breaths[.player] != nil
        if age + step >= timeout || !(isBreathing || isShouting == true) {
            breaths[.player] = nil
            firedWords = nil
            playerShoutAge = nil
        }
    }
}
