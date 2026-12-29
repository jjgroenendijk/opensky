// The MagicPort calls, each answered by the part that owns it.

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyWorldState
import simd

extension MagicCoordinator {
    public func noteEffectsRestored() {
        carriedSpells.noteEffectsRestored()
    }

    public func wantsCast(_ hand: SpellHand) -> Bool {
        castingCues.wantsCast(hand)
    }

    public func magicConditionResolution() -> MagicConditionResolution {
        conditionReads.magicConditionResolution()
    }

    public var playerGrabbedReference: ReferenceKey? {
        holdEffects.playerGrabbedReference
    }

    public func playerKnownSpells() -> [ResolvedSpell] {
        controlPanels.playerKnownSpells()
    }

    public func raceEffectLinks(base: FormID, actor: ReferenceKey) -> [SpellHitEffectLinks] {
        raceEffects.raceEffectLinks(base: base, actor: actor)
    }

    public var timeScales: MagicTimeScales {
        slowTimeClock.timeScales
    }

    public var reanimatedActors: Set<ReferenceKey> {
        Set(commanded.filter { $0.kind == .reanimated }.map(\.actor))
    }

    public func isArriving(_ actor: ReferenceKey) -> Bool {
        arrivalClips.holds(actor)
    }

    public func endArrival(of actor: ReferenceKey) {
        arrivalClips.end(actor)
    }

    public var summonFades: [ReferenceKey: Float] {
        summonCommands.summonFades
    }

    @discardableResult
    public func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        casterBridge.applySpellHit(hit)
    }

    public func playerStaff() -> (staff: HeldStaff, charge: EnchantmentCharge)? {
        heldStaves.playerStaff()
    }

    public func playerCasting() -> PlayerCastingReadout? {
        CastingReadouts(owner: self).playerCasting()
    }
}

extension MagicCoordinator {
    /// Reads what the player casts.
    struct CastingReadouts {
        let owner: MagicCoordinator

        func playerCasting() -> PlayerCastingReadout? {
            let world = owner.world
            guard let caster = owner.caster else { return nil }
            let book = world.actorValueHolder(for: .player).map(caster.spellbook.state(of:))
            let hands = SpellHand.allCases.map { hand in
                PlayerCastingHand(
                    hand: hand,
                    phase: caster.phase(of: hand, on: .player),
                    spell: caster.state(of: hand, on: .player).spell,
                    readied: book?.spell(in: hand),
                    pressed: owner.castingState.castPressed.contains(hand),
                    heldBySheathedPress: owner.castingState.sheathedPress[hand] != nil,
                    wantsCast: owner.castingCues.wantsCast(hand)
                )
            }
            return PlayerCastingReadout(hands: hands, cues: owner.castingCues.castingCueText)
        }
    }
}
