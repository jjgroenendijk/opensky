// The sound of a swing of the player, as detection hears it.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPerception
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld
import simd

extension AIDetectionSenseAdapter {
    var sound: Sound {
        Sound(game: game)
    }

    struct Sound {
        let game: any AIDetectionSenseHost

        /// A swing sounds at its weapon's `VNAM` level, or unarmed at the player
        /// record's `NAM8`.
        func playerSwingSound() -> Float {
            guard
                let settings = game.perception.runtime?.settings,
                let melee = game.combat.melee, melee.state.attackPhase != .idle
            else { return 0 }
            let unarmed = game.actorValues.runtime?.baseline(of: .player).soundLevel
            let level = (melee.weapon.weapon
                .flatMap { game.combat.items?.weapon($0)?.details.detectionSoundLevel }
                ?? unarmed).flatMap(DetectionSoundLevel.init(rawValue:)) ?? .normal
            return settings.actionSound(for: level)
        }
    }
}
