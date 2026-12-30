// Fades a body out before a script's `Reset` or a load door moves it, and then in again.

import OpenSkyFormatsESM
public import OpenSkyRendering
import OpenSkyScripting
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `ScriptBodyFadeAdapter` reads from the session.
@MainActor
public protocol ScriptBodyFadeHost: AnyObject, SendableMetatype {
    var gameSession: (any GameSessionPort)? { get }
    var renderer: (any RendererPort)? { get }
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
        bridge.natives.actor.fadedShares = { [state] in state.bodyFades.amounts }
        bridge.natives.actor.replaceFades = { [weak game = self.game, state] shares in
            state.bodyFades = BodyFades()
            state.waitingResets = shares
            game?.gameSession?.instancePoses.bodyFades = [:]
        }
        bridge.natives.actor.fadeBodyBackIn = { [state] in state.bodyFades.fadeBackIn($0) }
        ScriptObjectFadeAdapter(game: game, state: state).fill(bridge: bridge)
    }

    /// A body whose cell is not loaded gets its reset at once, with no fade.
    private func resumeResets() {
        guard !state.waitingResets.isEmpty, let bridge = state.bridge else { return }
        let waiting = state.waitingResets.sorted { $0.key < $1.key }
        state.waitingResets = [:]
        for (body, share) in waiting {
            if game.streamer.referenceEntry(key: body) == nil {
                bridge.finishWaitingReset(body)
            } else {
                state.bodyFades.fadeOut(body, opacity: 1 - share) { [weak bridge] in
                    bridge?.finishWaitingReset(body)
                }
            }
        }
    }

    /// The ends run last, so a body moves only after the frame that hides it.
    func advance(by delta: Float) {
        resumeResets()
        guard !state.bodyFades.isEmpty || !state.objectFades.isEmpty else { return }
        let streamer = game.streamer
        let ended = state.bodyFades.advance(by: delta) {
            streamer.referenceEntry(key: $0) != nil
        }
        let objects = ScriptObjectFadeAdapter(game: game, state: state)
        let objectEnds = objects.advance(by: delta)
        game.gameSession?.instancePoses.bodyFades = state.bodyFades.amounts
            .merging(state.objectFades.amounts, uniquingKeysWith: max)
            .reduce(into: [:]) { fades, entry in
                guard let formID = streamer.referenceEntry(key: entry.key)?.formID else { return }
                fades[formID.rawValue] = entry.value
            }
        game.gameSession?.instancePoses.lightBrightness = state.objectFades.brightness
            .reduce(into: [:]) { lights, entry in
                guard let formID = streamer.referenceEntry(key: entry.key)?.formID else { return }
                lights[formID.rawValue] = entry.value
            }
        ended.forEach { $0() }
        objects.finish(objectEnds)
    }
}
