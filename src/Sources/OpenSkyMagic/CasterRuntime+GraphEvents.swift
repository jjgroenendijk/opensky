// What a caster's graph tells its hands: a charge may start, or the casts break off.
// See docs/skyrim/magic/spellcasting.md#the-cast.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

/// The graph events that start and break off a hand's cast.
nonisolated enum HandCastGraphNames {
    static let beginLeft = "BeginCastLeft"
    static let beginRight = "BeginCastRight"
    static let sheathe = "weaponSheathe"

    static func begin(of hand: SpellHand) -> String {
        hand == .left ? beginLeft : beginRight
    }
}

extension CasterRuntime {
    /// Takes one graph event of `caster`. Any other name does nothing.
    func hearGraphEvent(_ name: String, on caster: ActorValueHolder, isStaggered: Bool) {
        let isNamed = { (other: String) in name.caseInsensitiveCompare(other) == .orderedSame }
        if isNamed(ShoutGraphNames.interrupt) {
            for hand in SpellHand.allCases {
                cancel(hand, on: caster, losesPayment: isStaggered)
            }
            return
        }
        if isNamed(HandCastGraphNames.sheathe) {
            for hand in SpellHand.allCases {
                cancel(hand, on: caster)
            }
            return
        }
        for hand in SpellHand.allCases where isNamed(HandCastGraphNames.begin(of: hand)) {
            hearBeginCast(hand, on: caster)
        }
    }

    private func hearBeginCast(_ hand: SpellHand, on caster: ActorValueHolder) {
        let hand = leadHand(of: hand, on: caster.key)
        var state = state(of: hand, on: caster.key)
        guard state.awaitsBeginCast, let spell = state.spell.flatMap(castable) else { return }
        state.hearBeginCast()
        casts[slot(hand, caster)] = state
        if chargeTime(of: spell, dual: state.isDualCast) <= 0 {
            record(hand, on: caster, finishCharge(hand, spell: spell, caster: caster))
        }
    }
}
