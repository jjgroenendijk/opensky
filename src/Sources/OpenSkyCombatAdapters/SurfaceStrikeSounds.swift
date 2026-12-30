// Which sounds of a strike on a wall or an object are heard.
// See docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

import OpenSkyAudio
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

struct SurfaceStrikeSounds {
    let motion: CombatMotionAdapter
}

extension SurfaceStrikeSounds {
    /// Both sounds of a strike on a surface, each inside its own maximum distance.
    func playSounds(of strike: SurfaceStrikeImpact, at position: SIMD3<Float>) {
        for sound in strike.sounds where isHeard(sound, at: position) {
            motion.playSound(sound, at: position)
        }
    }

    func isHeard(_ sound: FormID, at position: SIMD3<Float>) -> Bool {
        guard
            let listener = motion.game.gameSession?.freeFlyCamera.position,
            let limit = maximumDistance(of: sound)
        else { return true }
        return SurfaceStrikeImpact.isHeard(
            at: position, from: listener, maximumDistance: limit
        )
    }

    /// Nil when the sound's output model does not weaken it with distance.
    private func maximumDistance(of sound: FormID) -> Float? {
        guard
            let store = motion.game.combatRecords?.soundStore,
            let resolved = attempt({ try store.resolveAny(sound) }),
            let model = resolved.descriptor.outputModel
        else { return nil }
        return motion.game.effectsWorld.effects.records.outputModels
            .resolve(model, fromPlugin: EffectsBasePlugin.name)
            .flatMap { OutputModelProfile(model: $0.record).attenuation?.maximumDistance }
    }
}
