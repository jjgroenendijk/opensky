// The spell natives: the `Actor` spell family and `Spell.Cast`, chosen by call
// counts over the vanilla scripts. `PapyrusNativeTimingTable` says which are latent.
// A missing world or spellbook is a failure with a reason.
//
// Documented in docs/skyrim/scripting/papyrus-spell-natives.md, with the natives left out on
// purpose.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.SpellNatives {
    public static func installSpell(into registry: inout PapyrusNativeRegistry) {
        installSpellKnowledge(into: &registry)
        installSpellEquip(into: &registry)
        installSpellEffects(into: &registry)
        installSpellCast(into: &registry)
        installSoulTrap(into: &registry)
    }

    /// `bool TrapSoul(Actor akTarget)`: fills a gem the calling actor carries
    /// (<https://ck.uesp.net/wiki/TrapSoul_-_Actor>).
    private static func installSoulTrap(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "TrapSoul"
        ) { call, context in
            spellTarget(call, context) { actor, target in
                let trap = (actor.world as? PapyrusWorldStateBridge)?.natives.magic.trapSoul
                return .returned(.boolean(trap?(target, actor.key) ?? false))
            }
        })
    }

    /// `bool AddSpell(Spell akSpell, bool abVerbose = true)`,
    /// `bool RemoveSpell(Spell akSpell)` and `bool HasSpell(Form akForm)`.
    /// `abVerbose` shows the spell-added notice for the player. `HasSpell` finds a shout
    /// only in the actor's record.
    private static func installSpellKnowledge(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "AddSpell"
        ) { call, context in
            spellTarget(
                call, context, missing: "Cannot add a None spell to the actor"
            ) { actor, spell in
                let added = actor.world.roles.magic.addSpell(spell, to: actor.key)
                if added, boolean(call, at: 1, default: true) {
                    (actor.world as? PapyrusWorldStateBridge)?
                        .itemNoticeLines.postItemNotice(spell, to: actor.key, word: \.spellAdded)
                }
                return .returned(.boolean(added))
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "RemoveSpell"
        ) { call, context in
            spellTarget(call, context) { actor, spell in
                actor.world.roles.magic.removeSpell(spell, from: actor.key)
                return .returned(.boolean(true))
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "HasSpell"
        ) { call, context in
            spellTarget(
                call, context, missing: "No Spell or Shout passed to HasSpell"
            ) { actor, spell in
                guard let state = actor.world.roles.magic.spellState(for: actor.key) else {
                    return needsSpellbook(call)
                }
                let bridge = actor.world as? PapyrusWorldStateBridge
                let fromRecord = bridge?.spellEffects.knowsFromRecord(spell, on: actor.key) == true
                    || bridge?.scriptState.recordShouts(of: actor.key).contains(spell) == true
                return .returned(.boolean(state.knownSpells.contains(spell) || fromRecord))
            }
        })
    }

    /// `EquipSpell(Spell akSpell, int aiSource)`,
    /// `UnequipSpell(Spell akSpell, int aiSource)` and
    /// `Spell GetEquippedSpell(int aiSource)`
    /// (docs/skyrim/scripting/papyrus-spell-natives.md#equipping). The bridge reports each
    /// equip, so a refusal is counted.
    private static func installSpellEquip(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "EquipSpell"
        ) { call, context in
            spellSource(
                call, context, missing: "Cannot equip a None spell"
            ) { actor, spell, source in
                guard actor.world.roles.magic.equipSpell(spell, source: source, on: actor.key)
                else {
                    return failure(call, "EquipSpell could not ready that spell")
                }
                return .returned(.none)
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "UnequipSpell"
        ) { call, context in
            spellSource(
                call, context, missing: "Cannot unequip a None spell"
            ) { actor, spell, source in
                actor.world.roles.magic.unequipSpell(spell, source: source, on: actor.key)
                return .returned(.none)
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "GetEquippedSpell"
        ) { call, context in
            guard let actor = actorTarget(call, context) else {
                return needsActor(call)
            }
            guard let source = castingSource(call, at: 0) else {
                return failure(call, "Invalid casting source specified")
            }
            guard let state = actor.world.roles.magic.spellState(for: actor.key) else {
                return needsSpellbook(call)
            }
            guard let spell = state.spell(in: source) else {
                return .returned(.none)
            }
            return .returned(handle(spell, in: actor.world))
        })
    }

    /// `bool HasMagicEffect(MagicEffect akEffect)`,
    /// `bool HasMagicEffectWithKeyword(Keyword akKeyword)`,
    /// `bool DispelSpell(Spell akSpell)` and `DispelAllSpells()`. The checks read the
    /// actor's list of effects, active or not.
    private static func installSpellEffects(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "HasMagicEffect"
        ) { call, context in
            spellState(
                call, context, missing: "HasMagicEffect called with invalid Magic Effect"
            ) { state, effect in
                .returned(.boolean(state.activeEffects.contains(effect)))
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "HasMagicEffectWithKeyword"
        ) { call, context in
            spellState(
                call, context, missing: "HasMagicEffectWithKeyword called with invalid Keyword"
            ) { state, keyword in
                .returned(.boolean(state.effectKeywords.contains(keyword)))
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "DispelSpell"
        ) { call, context in
            spellTarget(call, context) { actor, spell in
                actor.world.roles.magic.dispelSpell(spell, on: actor.key)
                return .returned(.boolean(true))
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "DispelAllSpells"
        ) { call, context in
            guard let actor = actorTarget(call, context) else {
                return needsActor(call)
            }
            actor.world.roles.magic.dispelAllSpells(on: actor.key)
            return .returned(.none)
        })
    }

    /// `Cast(ObjectReference akSource, ObjectReference akTarget = None)`
    /// (<https://ck.uesp.net/wiki/Cast_-_Spell>), `RemoteCast(ObjectReference akSource,
    /// Actor akBlameActor, ObjectReference akTarget = None)`
    /// (<https://ck.uesp.net/wiki/RemoteCast_-_Spell>), and `Scroll.Cast`, which also takes
    /// one such scroll from an actor who carries one.
    private static func installSpellCast(into registry: inout PapyrusNativeRegistry) {
        for (script, name) in [("Spell", "Cast"), ("Spell", "RemoteCast"), ("Scroll", "Cast")] {
            registry.register(PapyrusNativeFunction(
                scriptName: script,
                functionName: name
            ) { call, context in
                guard
                    let bridge = context.world as? PapyrusWorldStateBridge,
                    let spell = call.receiver.flatMap(bridge.referenceKey(for:))
                else { return noObject(call, "Cannot cast a None form") }
                guard
                    let source = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
                else { return failure(call, "Cannot cast a spell from a None source") }
                let isRemote = name == "RemoteCast"
                let refusal = bridge.spellEffects.cast(ScriptedSpellCast(
                    spell: spell, source: source,
                    target: objectArgument(call, at: isRemote ? 2 : 1)
                        .flatMap(bridge.referenceKey(for:)),
                    blame: isRemote
                        ? objectArgument(call, at: 1).flatMap(bridge.referenceKey(for:)) : nil
                ))
                if let refusal {
                    return failure(call, refusal.scriptLog)
                }
                if script == "Scroll" {
                    bridge.spellEffects.useScroll(spell, from: source)
                }
                return .returned(.none)
            })
        }
    }

    // MARK: - Shared

    /// An `Actor` native whose argument 0 is a form: resolve the receiver and
    /// the argument, then run `body`. `missing` is the game's log line for `None`.
    private static func spellTarget(
        _ call: PapyrusNativeCall,
        _ context: PapyrusNativeContext,
        missing: String? = nil,
        body: ((world: any PapyrusWorldBridge, key: ReferenceKey), ReferenceKey)
            -> PapyrusNativeResult
    ) -> PapyrusNativeResult {
        guard let actor = actorTarget(call, context) else {
            return needsActor(call)
        }
        guard
            let handle = objectArgument(call, at: 0),
            let form = actor.world.referenceKey(for: handle)
        else {
            return failure(call, missing ?? "\(call.functionName) needs a form argument")
        }
        return body(actor, form)
    }

    /// An `Actor` native that reads one observation and compares argument 0
    /// against it.
    private static func spellState(
        _ call: PapyrusNativeCall,
        _ context: PapyrusNativeContext,
        missing: String,
        body: (PapyrusSpellState, ReferenceKey) -> PapyrusNativeResult
    ) -> PapyrusNativeResult {
        spellTarget(call, context, missing: missing) { actor, form in
            guard let state = actor.world.roles.magic.spellState(for: actor.key) else {
                return needsSpellbook(call)
            }
            return body(state, form)
        }
    }

    /// An `Actor` native taking a spell and a casting source. The instant source is refused.
    private static func spellSource(
        _ call: PapyrusNativeCall,
        _ context: PapyrusNativeContext,
        missing: String,
        body: ((world: any PapyrusWorldBridge, key: ReferenceKey), ReferenceKey, CastingSource)
            -> PapyrusNativeResult
    ) -> PapyrusNativeResult {
        spellTarget(call, context, missing: missing) { actor, spell in
            guard let source = castingSource(call, at: 1), source != .instant else {
                return failure(call, "Casting source is invalid")
            }
            return body(actor, spell, source)
        }
    }

    /// Argument `index` as a casting source, or nil when it is missing or names
    /// no documented source.
    static func castingSource(_ call: PapyrusNativeCall, at index: Int) -> CastingSource? {
        integer(call, at: index).flatMap(CastingSource.init(rawValue:))
    }

    /// The single failure a spell native returns when the session runs no
    /// spellbook — a synthetic scene with no SPEL index, where inventing an
    /// empty spellbook would read as an actor who has learned nothing.
    static func needsSpellbook(_ call: PapyrusNativeCall) -> PapyrusNativeResult {
        failure(call, "\(call.functionName) needs a session with a spellbook runtime")
    }
}

nonisolated extension ScriptedCastRefusal {
    /// The line the game writes to the script log.
    fileprivate var scriptLog: String {
        switch self {
        case .unknownSpell: "The session has no caster runtime or no such spell"
        case .permanentSpell:
            "Spell is permanent (e.g. an ability/addiction/disease) and cannot be Cast."
        case .sourceNotLoaded: "Ref is in an unloaded cell, so it cannot cast spells."
        case .insufficientMagicka: "The caster has too little magicka"
        }
    }
}
