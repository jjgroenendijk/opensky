// Cast input: held buttons become begin and release edges. A spell or staff in the right
// hand takes the attack button, one in the left the block button, like `ArcheryIntent`; an
// empty hand leaves its button to melee. Held levels, because casting is a hold.
// See docs/skyrim/magic/spellcasting.md.

import Foundation
public import OpenSkyGameData
public import OpenSkyMagicInterface

extension CasterRuntime {
    /// Takes one frame of cast intent and advances both hands.
    ///
    /// Edges rather than levels: a button that went down begins a cast and one
    /// that came up releases it, so a held button does not restart the charge
    /// sixty times a second. A hand holding no spell is left alone entirely,
    /// which is what leaves its button to melee.
    public func acceptFrame(_ intent: CastingIntent, on caster: ActorValueHolder) {
        let readied = spellbook.state(of: caster)
        for hand in SpellHand.allCases {
            let staff = staffs?.staffSpell(in: hand, of: caster)
            guard readied.spell(in: hand) != nil || staff != nil else {
                releaseIfHeld(hand, on: caster)
                continue
            }
            if
                let cast = state(of: hand, on: caster.key).spell,
                cast != staff?.key ?? readied.spell(in: hand)
            {
                cancel(hand, on: caster)
            }
            let held = intent.isHeld(hand)
            if held, !wasHeld(hand, on: caster.key) {
                press(hand, on: caster)
            } else if
                !held, wasHeld(hand, on: caster.key),
                // A press released while it waits is dropped: only the release goes on.
                waitingPresses.removeValue(forKey: slot(hand, caster)) == nil
            {
                release(hand, on: caster)
            }
            setHeld(hand, held, on: caster.key)
        }
        advanceWaitingPresses(delta: intent.deltaTime, on: caster)
        advance(delta: intent.deltaTime, on: caster)
    }

    /// Begins a cast, or holds the press back while the other hand may still join it
    /// (docs/skyrim/magic/casting-graph.md#a-dual-cast). The second press starts both.
    private func press(_ hand: SpellHand, on caster: ActorValueHolder) {
        if waitingPresses.removeValue(forKey: slot(hand.other, caster)) != nil {
            begin(hand.other, on: caster)
            begin(hand, on: caster)
        } else if mayBecomeDualCast(hand, on: caster) {
            waitingPresses[slot(hand, caster)] = 0
        } else {
            begin(hand, on: caster)
        }
    }

    /// Lets a lone press go on once it was held for longer than the window.
    private func advanceWaitingPresses(delta: Float, on caster: ActorValueHolder) {
        for hand in SpellHand.allCases {
            let slot = slot(hand, caster)
            guard let waited = waitingPresses[slot] else { continue }
            guard waited > Self.dualCastWindowSeconds + SpellCastState.secondTolerance else {
                waitingPresses[slot] = waited + max(0, delta)
                continue
            }
            waitingPresses[slot] = nil
            begin(hand, on: caster)
            // The window is over, so a later press of the other hand starts its own cast.
            casts[slot]?.addAge(waited)
        }
    }

    /// Drops a cast whose hand no longer holds a spell — an unequip mid-cast,
    /// which is otherwise a charge nothing can ever release.
    private func releaseIfHeld(_ hand: SpellHand, on caster: ActorValueHolder) {
        waitingPresses[slot(hand, caster)] = nil
        guard wasHeld(hand, on: caster.key) || phase(of: hand, on: caster.key).isCasting
        else { return }
        cancel(hand, on: caster)
        setHeld(hand, false, on: caster.key)
    }
}
