// Fades a dead body out before a script's `Reset` moves it.

import OpenSkyFormatsESM
import OpenSkyRendering
import OpenSkyScripting
public import OpenSkySessionInterface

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
        bridge.natives.actor.fadeOutBody = { [weak game = self.game, state] body, finish in
            guard game?.streamer.referenceEntry(key: body) != nil else { return false }
            state.bodyFades.start(body, finish: finish)
            return true
        }
    }

    /// The ends run last, so the new place shows without a fade.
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
