// The sound the player makes, as detection hears it: actions and spell casting.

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
        /// record's `NAM8`, and a cast at its first effect's casting sound level, for
        /// as long as it lasts.
        func playerActionSound() -> Float {
            guard let settings = game.perception.runtime?.settings else { return 0 }
            var loudest = playerCastingSound()
            if let melee = game.combat.melee, melee.state.attackPhase != .idle {
                let unarmed = game.actorValues.runtime?.baseline(of: .player).soundLevel
                let level = (melee.weapon.weapon
                    .flatMap { game.combat.items?.weapon($0)?.details.detectionSoundLevel }
                    ?? unarmed).flatMap(DetectionSoundLevel.init(rawValue:)) ?? .normal
                loudest = max(loudest, settings.actionSound(for: level))
            }
            return loudest
        }

        /// The loudest cast in a hand, which also leaves a sound event.
        func playerCastingSound() -> Float {
            guard let settings = game.perception.runtime?.settings else { return 0 }
            var loudest: Float = 0
            if let caster = game.magic.caster {
                for hand in SpellHand.allCases where caster.phase(of: hand).isCasting {
                    let spell = caster.state(of: hand).spell
                    let level = castingSoundLevel(spell, caster: caster)
                    loudest = max(
                        loudest,
                        settings.actionSound(for: level) * castingSoundFactor(spell, caster: caster)
                    )
                }
            }
            return loudest
        }

        /// Quiet Casting sets Mod Spell Casting Sound Event to 0, so nobody detects the cast.
        /// The sound the player hears stays the same.
        func castingSoundFactor(
            _ spell: ReferenceKey?,
            caster: any CasterRuntimePort
        ) -> Float {
            let spells = caster.spellbook.spells
            let resolved = spell.flatMap { spells.spell(key: $0) }
            var seams = ConditionContext()
            seams[resolution: SpellEvaluationResolution.self] =
                SpellEvaluationResolution(spell: resolved)
            let factor = game.perks.modified(
                1,
                at: .modSpellCastingSoundEvent,
                on: .player,
                subjects: { _ in
                    PerkEvaluationSubjects(owner: .player)
                        .binding(.spell, to: resolved.map(spells.conditionSubject(of:)))
                },
                seams: seams
            )
            return Self.castMakesNoise(factor) ? 1 : 0
        }

        /// The entry point answers yes or no: any value but 0 leaves the full noise.
        static func castMakesNoise(_ value: Float) -> Bool {
            value != 0
        }

        func castingSoundLevel(
            _ spell: ReferenceKey?, caster: any CasterRuntimePort
        ) -> DetectionSoundLevel {
            guard
                let spell,
                let record = caster.spellbook.record(spell),
                let raw = record.effects.lazy
                    .compactMap({ $0.effect?.effect.data?.castingSoundLevel })
                    .first
            else { return .normal }
            return DetectionSoundLevel(rawValue: raw) ?? .normal
        }
    }
}
