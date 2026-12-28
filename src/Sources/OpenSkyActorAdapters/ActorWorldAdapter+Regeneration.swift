// What regeneration reads beside combat and casting: the bleedout, the essential flags, the
// health perks, and the player's Fortify spells.
// See docs/skyrim/progression/actor-value-store.md#regeneration.

import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface

extension ActorWorldAdapter {
    public func isBleedingOut(_ key: ReferenceKey) -> Bool {
        regeneration.isBleedingOut(key)
    }

    public func isUnkillable(_ key: ReferenceKey) -> Bool {
        regeneration.isUnkillable(key)
    }

    public func recoveredHealth(_ gain: Float, of key: ReferenceKey) -> Float {
        regeneration.recoveredHealth(gain, of: key)
    }

    public func playerSpellModifier(of kind: ActorValueKind) -> Float {
        regeneration.playerSpellModifier(of: kind)
    }
}

struct ActorRegenerationReads {
    let game: any ActorBreathHost & ActorWorldHost

    func isBleedingOut(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.scriptedState(of: key).flag(ScriptedStateName.bleedingOut) == true
    }

    func isUnkillable(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.actorFlags(of: key)?
            .isDisjoint(with: [.essential, .protected]) == false
    }

    func recoveredHealth(_ gain: Float, of key: ReferenceKey) -> Float {
        guard gain > 0 else { return gain }
        return game.perks.modified(
            gain, at: .modRecoveredHealth, on: key,
            subjects: { PerkEvaluationSubjects(owner: $0) }
        )
    }

    /// An ability, a worn enchantment, a potion, and food count; a spell and a timed
    /// enchantment do not.
    func playerSpellModifier(of kind: ActorValueKind) -> Float {
        let index = ActorValueIdentity.index(of: kind)
        return (game.magic.effects?.active(on: .player) ?? []).filter {
            $0.source.kind == .spell || ($0.source.kind == .enchantment && $0.mode != .constant)
        }.flatMap(\.values).filter { $0.index == index }.reduce(0) { $0 + $1.applied }
    }
}
