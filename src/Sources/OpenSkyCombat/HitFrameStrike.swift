// The hand and the weapon one hit frame strikes with.
// See docs/skyrim/combat/hit-frames.md#blows.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface

nonisolated struct HitFrameStrike: Equatable, Sendable {
    let hand: MeleeStrikeHand
    let weapon: MeleeWeaponProfile

    /// The right hand's strike.
    init(right: MeleeWeaponProfile) {
        hand = .right
        weapon = right
    }

    /// `attacksLeft` is the attack's own hand. `left` is nil in a hand without a weapon,
    /// which strikes as a fist.
    init(
        _ frame: HitFrameEvent, attacksLeft: Bool, right: MeleeWeaponProfile,
        left: MeleeWeaponProfile?
    ) {
        guard frame.namesLeft || attacksLeft else {
            hand = .right
            weapon = right
            return
        }
        if left == nil, frame.namesLeft, right.handType.occupiesBothHands {
            hand = .right
            weapon = right
            return
        }
        hand = .left
        // A creature's bare hands are one profile.
        weapon = left ?? (right.handType == .handToHand ? right : .unarmed)
    }
}
