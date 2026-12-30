// Spell-property condition functions, indices from xEdit wbDefinitionsTES5.pas: 39
// GetDisease, 500 EPAlchemyGetMakingPoison, 501 EPAlchemyEffectHasKeyword, 596
// SpellHasKeyword, 602 IsWardState, 627 IsDualCasting, 693 EPMagic_SpellHasKeyword,
// 696 EPMagic_SpellHasSkill, 713 SpellHasCastingPerk, 721 IsPoison, 724
// EffectWasDualCast. See docs/skyrim/scripting/condition-functions-world.md#spells.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// The spell a perk entry point is evaluated for, such as `Mod Spell Cost`.
nonisolated public struct SpellEvaluationResolution: ConditionResolution, Sendable {
    public static let empty = SpellEvaluationResolution(spell: nil)

    public let spell: ResolvedSpell?
    /// The effect keywords of a potion being drunk, which is no `SPEL`.
    public let potionKeywords: Set<ReferenceKey>?

    public init(spell: ResolvedSpell?, potionKeywords: Set<ReferenceKey>? = nil) {
        self.spell = spell
        self.potionKeywords = potionKeywords
    }
}

/// The potion or poison being made at an alchemy station, and the effect in question.
nonisolated public struct AlchemyConditionResolution: ConditionResolution, Sendable {
    public static let empty = AlchemyConditionResolution(isPoison: nil, effect: nil)

    /// Nil outside an alchemy evaluation.
    public let isPoison: Bool?
    public let effect: ResolvedMagicEffect?

    public init(isPoison: Bool?, effect: ResolvedMagicEffect?) {
        self.isPoison = isPoison
        self.effect = effect
    }
}

nonisolated extension ConditionContext {
    public var alchemy: AlchemyConditionResolution {
        _read { yield self[resolution: AlchemyConditionResolution.self] }
        set { self[resolution: AlchemyConditionResolution.self] = newValue }
    }
}

nonisolated extension ResolvedSpell {
    /// The costliest effect's magic skill, which is the spell's school.
    public var magicSkill: Int32? {
        effects.max { $0.cost < $1.cost }?.effect?.effect.data?.magicSkill
    }

    func hasEffectKeyword(_ keyword: ReferenceKey, in store: MagicEffectStore) -> Bool {
        effects.contains { $0.effect.map { store.keywordKeys(of: $0).contains(keyword) } == true }
    }
}

nonisolated extension ConditionFunctionsMagic {
    nonisolated enum ConditionFunctionsSpell {
        static func installSpellProperties(_ registry: inout ConditionFunctionRegistry) {
            registry.register(ConditionFunction(
                index: 596, name: "SpellHasKeyword", parameter1: .integer, parameter2: .formID
            ) { call in
                ConditionFunctionsMagic.castingSource(call, index: 596) { state, source in
                    guard let spellKey = state.chosenSpell(in: source) else { return .success(0) }
                    return spellKeyword(
                        call,
                        spell: call.context.magic.spells?.spell(key: spellKey)
                    )
                }
            })
            // See docs/skyrim/scripting/condition-functions-states.md.
            registry.register(ConditionFunction(
                index: 595, name: "IsCurrentSpell", parameter1: .formID, parameter2: .integer
            ) { call in
                isCurrentSpell(call)
            })
            registry.register(ConditionFunction(
                index: 693, name: "EPMagic_SpellHasKeyword", parameter1: .formID
            ) { call in
                if
                    let potion = call.context[resolution: SpellEvaluationResolution.self]
                        .potionKeywords
                {
                    return call.parameter1.flatMap { call.context.magic.key(of: $0.asFormID) }
                        .map { .success(ConditionFunctions.isTrue(potion.contains($0))) }
                        ?? .failure(.unavailableMagic(.record))
                }
                return evaluatedSpell(call) { spell in
                    spellKeyword(call, spell: spell, parameter: call.parameter1)
                }
            })
            registry.register(ConditionFunction(
                index: 696, name: "EPMagic_SpellHasSkill", parameter1: .integer
            ) { call in
                evaluatedSpell(call) { spell in
                    let skill = call.parameter1.map { spell.magicSkill == $0.asInt32 } ?? false
                    return .success(ConditionFunctions.isTrue(skill))
                }
            })
            registry.register(ConditionFunction(
                index: 713, name: "SpellHasCastingPerk", parameter1: .formID
            ) { call in
                guard
                    let perk = call.parameter1
                        .flatMap({ call.context.magic.key(of: $0.asFormID) })
                else {
                    return .failure(.unavailableMagic(.record))
                }
                return evaluatedSpell(call) { spell in
                    let own = spell.data?.halfCostPerk.flatMap { link in
                        call.context.magic.spells?.resolvedID(link, fromPlugin: spell.sourcePlugin)
                    }
                    let ownPerk = own.map(ReferenceKey.init(resolved:))
                    return .success(ConditionFunctions.isTrue(ownPerk == perk))
                }
            })
            installDisease(&registry)
            installCastStateMagic(&registry)
            installShoutVariation(&registry)
        }

        private static func installDisease(_ registry: inout ConditionFunctionRegistry) {
            registry.register(ConditionFunction(index: 39, name: "GetDisease") { call in
                ConditionFunctionsMagic.magicState(call).map { state in
                    let spells = call.context.magic.spells
                    let sick = state.knownSpells.contains {
                        spells?.spell(key: $0)?.spellType == .disease
                    }
                    return ConditionFunctions.isTrue(sick)
                }
            })
        }

        /// A dead actor shouts nothing.
        private static func installShoutVariation(
            _ registry: inout ConditionFunctionRegistry
        ) {
            registry.register(ConditionFunction(
                index: 676, name: "GetCurrentShoutVariation"
            ) { call in
                call.referenceKey().map { key in
                    guard call.context.actors.state(for: key)?.isDead != true else { return -1 }
                    return Float(call.context.magic.state(of: key)?.shoutVariation ?? -1)
                }
            })
        }

        /// `IsDualCasting` and `IsWardState` read the run-on's magic; `EffectWasDualCast`
        /// reads the cast behind the effect whose conditions are being checked.
        private static func installCastStateMagic(_ registry: inout ConditionFunctionRegistry) {
            registry.register(ConditionFunction(index: 627, name: "IsDualCasting") { call in
                ConditionFunctionsMagic.magicState(call)
                    .map { ConditionFunctions.isTrue($0.isDualCasting) }
            })
            registry.register(ConditionFunction(index: 724, name: "EffectWasDualCast") { call in
                let cast = call.context[resolution: MagicApplicationContext.self]
                return .success(ConditionFunctions.isTrue(cast.isDualCast))
            })
            registry
                .register(ConditionFunction(
                    index: 602,
                    name: "IsWardState",
                    parameter1: .integer
                ) { call in
                    ConditionFunctionsMagic.magicState(call)
                        .map { ConditionFunctions.isTrue(call.parameter1?.asInt32 == $0.wardState) }
                })
            for (index, name) in [(UInt16(500), "EPAlchemyGetMakingPoison"), (721, "IsPoison")] {
                registry.register(ConditionFunction(index: index, name: name) { call in
                    guard let isPoison = call.context.alchemy.isPoison else {
                        return .failure(.unavailableData(.alchemy))
                    }
                    return .success(ConditionFunctions.isTrue(isPoison))
                })
            }
            registry.register(ConditionFunction(
                index: 501, name: "EPAlchemyEffectHasKeyword", parameter1: .formID
            ) { call in
                guard
                    let effect = call.context.alchemy.effect,
                    let store = call.context.magic.effects,
                    let keyword = call.parameter1
                        .flatMap({ call.context.magic.key(of: $0.asFormID) })
                else { return .failure(.unavailableData(.alchemy)) }
                let hasKeyword = store.keywordKeys(of: effect).contains(keyword)
                return .success(ConditionFunctions.isTrue(hasKeyword))
            })
        }

        /// A run-on that is no actor, and a source that holds no chosen spell, answer 0.
        private static func isCurrentSpell(_ call: ConditionCall)
            -> Result<Float, ConditionFailure>
        {
            guard let spell = call.parameter1, let source = call.parameter2 else {
                return .failure(.unresolvedParameter(595))
            }
            guard let wanted = call.context.magic.key(of: spell.asFormID) else {
                return .failure(.unavailableMagic(.record))
            }
            return call.referenceKey().flatMap { key in
                guard
                    !call.isKnownNonActor(key), let source = CastingSource(rawValue: source.asInt32)
                else { return .success(0) }
                return ConditionFunctionsMagic.magicState(call).map {
                    ConditionFunctions.isTrue($0.chosenSpell(in: source) == wanted)
                }
            }
        }

        private static func evaluatedSpell(
            _ call: ConditionCall,
            read: (ResolvedSpell) -> Result<Float, ConditionFailure>
        ) -> Result<Float, ConditionFailure> {
            guard let spell = call.context[resolution: SpellEvaluationResolution.self].spell else {
                return .failure(.unavailableMagic(.equippedSpell))
            }
            return read(spell)
        }

        /// Whether any effect of `spell` carries the keyword parameter.
        private static func spellKeyword(
            _ call: ConditionCall,
            spell: ResolvedSpell?,
            parameter: Condition.Parameter? = nil
        ) -> Result<Float, ConditionFailure> {
            guard
                let spell,
                let store = call.context.magic.effects,
                let keyword = (parameter ?? call.parameter2)
                    .flatMap({ call.context.magic.key(of: $0.asFormID) })
            else { return .failure(.unavailableMagic(.record)) }
            return .success(ConditionFunctions.isTrue(spell.hasEffectKeyword(keyword, in: store)))
        }
    }
}
