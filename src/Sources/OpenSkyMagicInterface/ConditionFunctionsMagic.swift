// Magic condition functions, reading only the `magic` seam. Raw indices from xEdit
// wbDefinitionsTES5.pas: 214 HasMagicEffect, 223 IsSpellTarget, 264 HasSpell, 570
// HasEquippedSpell, 571 GetCurrentCastingType, 572 GetCurrentDeliveryType, 632
// IsCasting, 699 HasMagicEffectKeyword. `HasMagicEffect` counts every effect a spell
// acting on the actor can apply, active or not. See docs/skyrim/scripting/condition-functions.md.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated public enum ConditionFunctionsMagic {
    public static func installMagic(_ registry: inout ConditionFunctionRegistry) {
        installSpellKnowledge(&registry)
        installEffectPresence(&registry)
        installCastingState(&registry)
        ConditionFunctionsMagic.ConditionFunctionsSpell.installSpellProperties(&registry)
    }

    // MARK: - Knowing a spell, and being its target

    private static func installSpellKnowledge(_ registry: inout ConditionFunctionRegistry) {
        // "Checks to see if this actor has the given Spell or Shout."
        // (<https://ck.uesp.net/wiki/HasSpell_-_Actor>, the Papyrus twin of the
        // condition function) A shout is a SHOU record, which no store here
        // carries, so a parameter naming one is an unavailable record rather
        // than an actor that does not know it.
        registry.register(ConditionFunction(
            index: 264,
            name: "HasSpell",
            parameter1: .formID
        ) { call in
            Self.magicParameter(call, index: 264) { state, spell in
                .success(ConditionFunctions.isTrue(state.knownSpells.contains(spell)))
            }
        })

        // "Returns True if the calling reference is currently being affected by
        // the specified spell, enchantment, ingredient, or potion."
        // (<https://ck.uesp.net/wiki/IsSpellTarget>) Four record types, which
        // is why this compares the *source* of each active effect rather than
        // its MGEF: `ActiveEffectSource.record` already names whichever of the
        // four applied it.
        registry.register(ConditionFunction(
            index: 223,
            name: "IsSpellTarget",
            parameter1: .formID
        ) { call in
            Self.magicParameter(call, index: 223) { state, record in
                .success(ConditionFunctions.isTrue(state.effectSources.contains(record)))
            }
        })
    }

    // MARK: - Carrying an effect

    private static func installEffectPresence(_ registry: inout ConditionFunctionRegistry) {
        // "If the calling reference is being affected by a Spell that can
        // potentially apply the specified Magic Effect, then the condition
        // function returns 1." (<https://ck.uesp.net/wiki/HasMagicEffect>)
        registry.register(ConditionFunction(
            index: 214,
            name: "HasMagicEffect",
            parameter1: .formID
        ) { call in
            Self.magicParameter(call, index: 214) { state, effect in
                .success(ConditionFunctions.isTrue(state.canApply(effect)))
            }
        })

        // "If the calling reference is being affected by a Spell that can
        // potentially apply a Magic Effect with the specified Keyword, then the
        // condition function returns 1."
        // (<https://ck.uesp.net/wiki/HasMagicEffectKeyword>)
        registry.register(ConditionFunction(
            index: 699,
            name: "HasMagicEffectKeyword",
            parameter1: .formID
        ) { call in
            Self.magicParameter(call, index: 699) { state, keyword in
                guard
                    let answer = call.context.magic.hasEffectKeyword(keyword, on: state)
                else { return .failure(.unavailableMagic(.record)) }
                return .success(ConditionFunctions.isTrue(answer))
            }
        })
    }

    // MARK: - What a hand is doing

    private static func installCastingState(_ registry: inout ConditionFunctionRegistry) {
        // Whether the casting source holds a spell
        // (<https://ck.uesp.net/wiki/HasEquippedSpell>). The spell parameter is
        // unselectable in the editor, so xEdit types it as a casting source.
        registry.register(ConditionFunction(
            index: 570,
            name: "HasEquippedSpell",
            parameter1: .integer
        ) { call in
            Self.castingSource(call, index: 570) { state, source in
                .success(ConditionFunctions.isTrue(state.chosenSpell(in: source) != nil))
            }
        })

        // "GetCurrentCastingType or GetCasting will return the Casting Type for
        // the spell currently equipped on the reference actor's Casting Source
        // ... 0 - Constant Effect, 1 - Fire And Forget, 2 - Concentration"
        // (<https://ck.uesp.net/wiki/GetCurrentCastingType>)
        registry.register(ConditionFunction(
            index: 571,
            name: "GetCurrentCastingType",
            parameter1: .integer
        ) { call in
            Self.readiedSpell(call, index: 571, choose: { $0.castOrChosenSpell(in: $1) }, read: {
                Self.castingTypeValue(of: $0)
            })
        })

        // "0 - Self, 1 - Contact, 2 - Aimed, 3 - Target Actor, 4 - Target Location"
        // (<https://ck.uesp.net/wiki/GetCurrentDeliveryType>). The record calls 1 "Touch".
        registry.register(ConditionFunction(
            index: 572,
            name: "GetCurrentDeliveryType",
            parameter1: .integer
        ) { call in
            Self.readiedSpell(call, index: 572, choose: { $0.chosenSpell(in: $1) }, read: {
                Self.deliveryValue(of: $0)
            })
        })

        // No Creation Kit page survives for `IsCasting`, so its return is read
        // from the shape the data authors: all twenty vanilla conditions leave
        // both parameter words zero and compare against 0 or 1, which is the
        // no-parameter boolean signature. OpenSky answers it from the cast
        // state machine — charging, ready or concentrating in either hand.
        registry.register(ConditionFunction(
            index: 632,
            name: "IsCasting"
        ) { call in
            Self.magicState(call).map { ConditionFunctions.isTrue($0.isCasting) }
        })
    }

    // MARK: - Shared

    /// The magic state of this condition's run-on reference, or
    /// `.unavailableMagic(.actor)`.
    ///
    /// The two-step is `ConditionCall.actorState()`'s and for the same reason:
    /// "the run-on named nothing" and "the named thing is not an actor this
    /// session tracks magic for" are different gaps.
    static func magicState(
        _ call: ConditionCall
    ) -> Result<MagicConditionState, ConditionFailure> {
        call.referenceKey().flatMap { key in
            guard let state = call.context.magic.state(of: key) else {
                return .failure(.unavailableMagic(.actor))
            }
            return .success(state)
        }
    }

    /// One function whose parameter #1 is a FormID naming a record: resolve the
    /// parameter to runtime identity, resolve the run-on to magic state, then
    /// let `answer` compare the two.
    static func magicParameter(
        _ call: ConditionCall,
        index: UInt16,
        answer: (MagicConditionState, ReferenceKey)
            -> Result<Float, ConditionFailure>
    ) -> Result<Float, ConditionFailure> {
        guard let parameter = call.parameter1 else {
            return .failure(.unresolvedParameter(index))
        }
        guard let record = call.context.magic.key(of: parameter.asFormID) else {
            return .failure(.unavailableMagic(.record))
        }
        return magicState(call).flatMap { answer($0, record) }
    }

    /// One function whose parameter #1 is a casting source: resolve the run-on to
    /// magic state, then let `answer` read that source.
    static func castingSource(
        _ call: ConditionCall,
        index: UInt16,
        answer: (MagicConditionState, CastingSource) -> Result<Float, ConditionFailure>
    ) -> Result<Float, ConditionFailure> {
        guard
            let parameter = call.parameter1,
            let source = CastingSource(rawValue: parameter.asInt32)
        else {
            return .failure(.unresolvedParameter(index))
        }
        return magicState(call).flatMap { answer($0, source) }
    }

    /// One function that reads a SPIT field of the spell `choose` finds at parameter
    /// #1's casting source.
    ///
    /// A source holding nothing is `.unavailableMagic(.equippedSpell)` rather
    /// than a number: every value both functions return names a real casting
    /// type or delivery, so there is none left over to mean "no spell".
    static func readiedSpell(
        _ call: ConditionCall,
        index: UInt16,
        choose: (MagicConditionState, CastingSource) -> ReferenceKey?,
        read: (ResolvedSpell) -> Float?
    ) -> Result<Float, ConditionFailure> {
        castingSource(call, index: index) { state, source in
            guard let spell = choose(state, source) else {
                return .failure(.unavailableMagic(.equippedSpell))
            }
            guard
                let record = call.context.magic.spells?.spell(key: spell),
                let value = read(record)
            else {
                return .failure(.unavailableMagic(.record))
            }
            return .success(value)
        }
    }

    /// SPIT casting type as the condition function numbers it, or nil for a
    /// value outside the documented three. A scroll's casting type is xEdit's
    /// SCRL-only 3, which `GetCurrentCastingType` does not name.
    static func castingTypeValue(of spell: ResolvedSpell) -> Float? {
        switch spell.data?.castingType {
        case .constantEffect: 0
        case .fireAndForget: 1
        case .concentration: 2
        case .scroll, .unknown, nil: nil
        }
    }

    /// MGEF delivery as the condition function numbers it, or nil for a
    /// mod-authored value this build has no name for.
    static func deliveryValue(of spell: ResolvedSpell) -> Float? {
        switch spell.data?.delivery {
        case .selfTarget: 0
        case .touch: 1
        case .aimed: 2
        case .targetActor: 3
        case .targetLocation: 4
        case .unknown, nil: nil
        }
    }
}
