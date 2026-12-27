// Hands the live hazards to the effects each frame and plays their sounds.
// See docs/skyrim/magic/hazard-looks.md.

import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
public import OpenSkySessionInterface

/// What `EffectsHazardLooksAdapter` reads from the session.
@MainActor
public protocol EffectsHazardLooksHost: AnyObject, SendableMetatype {
    var effects: any EffectsPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hazardWorld: any HazardWorldPort { get }
    var hazards: any HazardPort { get }
}

/// Part of the effects frame step, over its own narrow host.
struct EffectsHazardLooksAdapter {
    let game: any EffectsHazardLooksHost
    let state: EffectsPartState

    func step(_ seconds: Float) {
        let shown = game.hazards.runtime.active.values.sorted { $0.id < $1.id }
            .map { ShownHazard($0, look: look(of: $0.spec.hazard)) }
        let changes = game.effects.showHazards(shown, seconds: seconds)
        for id in changes.ended {
            game.hazards.remove(id)
        }
        let director = game.gameSession?.soundDirector
        for hazard in changes.stopped {
            if let sound = sound(of: hazard) {
                director?.stopSound(formID: sound, source: hazard.id)
            }
        }
        for hazard in changes.started {
            if let sound = sound(of: hazard) {
                director?.playSound(formID: sound, source: hazard.id, at: hazard.position)
            }
        }
    }

    private func look(of hazard: ReferenceKey) -> HazardLook {
        if let known = state.hazardLooks[hazard] {
            return known
        }
        let look = game.hazardWorld.hazardLook(for: hazard) ?? HazardLook()
        state.hazardLooks[hazard] = look
        return look
    }

    private func sound(of hazard: ShownHazard) -> FormID? {
        hazard.look.sound.flatMap(game.effects.records.loadOrderFormID)
    }
}
