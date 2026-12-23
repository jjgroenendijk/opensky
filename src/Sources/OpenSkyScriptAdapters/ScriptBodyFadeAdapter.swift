// Fades a body out before a script's `Reset` or a load door moves it, and then in again.

import OpenSkyFormatsESM
import OpenSkyRendering
import OpenSkyScripting
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `ScriptBodyFadeAdapter` reads from the session.
@MainActor
public protocol ScriptBodyFadeHost: AnyObject, SendableMetatype {
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `ScriptWorldAdapter`, over its own narrow host.
struct ScriptBodyFadeAdapter {
    let game: any ScriptBodyFadeHost
    let state: ScriptPartState

    func fill(bridge: PapyrusWorldStateBridge) {
        bridge.natives.actor.fadeOutBody = { [weak game = self.game, state] body, seconds, finish in
            guard
                let game,
                let entry = game.streamer.referenceEntry(key: body) else { return false }
            let faded = game.gameSession?.instancePoses.fades[entry.formID.rawValue] ?? 0
            state.bodyFades.fadeOut(body, opacity: 1 - faded, seconds: seconds, finish: finish)
            return true
        }
        bridge.natives.actor.fadeBodyBackIn = { [state] in state.bodyFades.fadeBackIn($0) }
    }

    /// The ends run last, so a body moves only after the frame that hides it.
    func advance(by delta: Float) {
        guard !state.bodyFades.isEmpty else { return }
        let streamer = game.streamer
        let ended = state.bodyFades.advance(by: delta) {
            streamer.referenceEntry(key: $0) != nil
        }
        game.gameSession?.instancePoses.bodyFades = state.bodyFades.amounts
            .reduce(into: [:]) { fades, entry in
                guard let formID = streamer.referenceEntry(key: entry.key)?.formID else { return }
                fades[formID.rawValue] = entry.value
            }
        ended.forEach { $0() }
    }
}
