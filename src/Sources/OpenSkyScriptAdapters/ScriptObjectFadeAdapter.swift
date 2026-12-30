// Fades the objects that a script enables or disables with a fade.

import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScripting
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Part of `ScriptWorldAdapter`, over the host of `ScriptBodyFadeAdapter`, which draws the
/// fades of both.
struct ScriptObjectFadeAdapter {
    let game: any ScriptBodyFadeHost
    let state: ScriptPartState

    func fill(bridge: PapyrusWorldStateBridge) {
        let isActor = { [weak bridge] (key: ReferenceKey) in
            bridge?.isNonPlayerActor(key) == true
        }
        bridge.natives.objectFade.start = { [weak game = self.game, state] key, fadesIn, call in
            let formID = game?.streamer.referenceEntry(key: key)?.formID.rawValue
            let faded = formID.flatMap { game?.gameSession?.instancePoses.fades[$0] } ?? 0
            let shown = fadesIn ? 0 : 1 - faded
            state.objectFades.start(key, fadesIn: fadesIn, from: shown, call: call)
            if isActor(key) {
                state.objectFades.jumpToStart(key)
            }
        }
        bridge.natives.objectFade.fadesIn = { [state] in state.objectFades.fadesIn($0) }
        bridge.natives.objectFade.cancel = { [state] in state.objectFades.cancel($0) }
        bridge.natives.objectFade.replace = { [state] waiting in
            state.objectFades = ObjectFades()
            waiting.forEach { state.objectFades.hold($0) }
        }
    }

    func advance(by delta: Float) -> ObjectFades.Ends {
        let (streamer, session) = (game.streamer, game.gameSession)
        return state.objectFades.advance(by: delta, drawing: { key in
            guard let entry = streamer.referenceEntry(key: key) else { return .noModel }
            if let cell = streamer.cellLocation(of: key), streamer.awaitsRebuild(of: cell) {
                return .building
            }
            return switch session?.drawing(of: entry.formID.rawValue) {
            case .inView?: .inView
            case .outOfView?: .outOfView
            case .noModel?, nil: .noModel
            }
        }, light: { key in
            let formID = streamer.referenceEntry(key: key)?.formID.rawValue
            guard let light = game.renderer?.scene.pointLights.first(where: {
                $0.reference != 0 && $0.reference == formID
            }) else { return .none }
            return light.animation == nil ? .steady : .animated
        })
    }

    func finish(_ ends: ObjectFades.Ends) {
        ends.shown.forEach { state.bridge?.finishFade(of: $0, isShown: true) }
        ends.gone.forEach { state.bridge?.finishFade(of: $0, isShown: false) }
        ends.calls.forEach { state.bridge?.finishFadeWait($0) }
    }
}
