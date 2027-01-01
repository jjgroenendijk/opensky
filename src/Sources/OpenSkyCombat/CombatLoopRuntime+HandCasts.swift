// One step of the magic of an NPC fighter: the loop of each hand, of its voice, and of its
// potions, beside its movement and its swings
// (docs/skyrim/combat/npc-casting.md, docs/skyrim/combat/npc-shouts.md).

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopRuntime {
    /// Breaks off every cast of `key`'s hands. A stagger loses what was paid.
    func stopCasts(of key: ReferenceKey, losesPayment: Bool = false) {
        guard let magic = magics[key], let world else { return }
        for (hand, state) in magic.hands where state.cast.isCasting {
            world.combatMagic.stop(in: hand, by: key, losesPayment: losesPayment)
        }
        magics[key]?.resetHands()
    }

    struct FighterMagicSteps {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let target: MeleeTarget
        let inputs: CombatBehaviorInputs

        var magic: any CombatMagicWorld {
            world.combatMagic
        }

        var key: ReferenceKey {
            actor.key
        }

        func run() {
            guard var state = owner.magics[key] else { return }
            state.advance(by: CombatLoopRuntime.fixedStepSeconds)
            guard !state.isEmpty else {
                owner.magics[key] = state
                return
            }
            owner.magics[key] = state
            guard let caster = magic.caster(of: key) else { return }
            dropLostItems(caster)
            guard !breaksOff else {
                owner.stopCasts(
                    of: key, losesPayment: owner.machines[key]?.phase == .staggered
                )
                return
            }
            let now = SituationReads(steps: self, caster: caster)
            if owner.magics[key]?.isWarding == true {
                owner.magics[key]?.lookForShots { magic.hasShotOnItsWay(to: key) }
                if now.isThreatened {
                    owner.magics[key]?.secondsSinceThreat = 0
                }
            }
            let isLeftFirst = owner.weaponChoices[key]?.leftHandFirst ?? false
            for hand in isLeftFirst ? [SpellHand.left, .right] : [.right, .left] {
                stepHand(hand, caster: caster, now: now)
            }
            stepShout(caster, now: now)
            stepPotion(now)
        }

        /// A stagger, a raised guard, and a bash break every cast off.
        private var breaksOff: Bool {
            guard let machine = owner.machines[key] else { return true }
            return machine.phase == .staggered || machine.phase == .blocking || machine.isBashing
        }

        /// A used-up scroll and a spell that a script took leave their hands.
        private func dropLostItems(_ caster: CombatCaster) {
            for (hand, held) in owner.magics[key]?.hands ?? [:] {
                let isHeld = held.item.isStaff
                    ? caster.staffCharge[hand] != nil : caster.readied[hand] == held.item.spell
                if !isHeld {
                    owner.magics[key]?.empty(hand)
                }
            }
        }

        // MARK: - Hands

        private func stepHand(
            _ hand: SpellHand, caster: CombatCaster, now: SituationReads
        ) {
            guard let held = owner.magics[key]?.hands[hand] else { return }
            let item = held.cast.isCasting
                ? held.item : magic.refreshed(held.item, of: key, against: target.key)
            let read = castInputs(item, in: hand, caster: caster, now: now)
            var cast = held.cast
            let order = cast.step(
                by: CombatLoopRuntime.fixedStepSeconds, read,
                aims: { aims(within: $0, with: item, in: hand, now: now) },
                roll: { owner.unitRoll() }
            )
            if case .running = cast.stage, held.cast.runningSeconds == 0 {
                owner.magics[key]?.noteUse(of: item)
            }
            store(cast, in: hand)
            if let order {
                carryOut(order, item: item, in: hand, now: now)
            }
            let release = releaseSeconds(of: owner.magics[key]?.hands[hand], in: hand)
            owner.magics[key]?.update(hand) { $0.releaseSeconds = release }
            if cast.isCasting, item.needsAim, now.sees(for: item) {
                world.turnCombatActor(key, toward: now.aimPoint(of: item))
            }
        }

        private func aims(
            within limit: Float, with item: CombatMagicItem, in hand: SpellHand,
            now: SituationReads
        ) -> Bool {
            // A reanimation leaves without a test of the angle or the path.
            guard item.corpse == nil else { return true }
            let held = owner.magics[key]?.hands[hand]
            let release = held?.releaseSeconds ?? 0
            guard now.faces(within: limit, for: item, releaseSeconds: release)
            else { return false }
            let isBlocked = held?.line.isBlocked ?? false
            let test = now.test(item, aimsNormally: isBlocked, releaseSeconds: release)
            owner.magics[key]?.update(hand) {
                $0.aimsNormally = isBlocked
                switch test {
                case .lost, .outOfRange:
                    break
                case .blocked:
                    $0.line.note(isClear: false)
                case let .clear(aim):
                    $0.line.note(isClear: true)
                    $0.aim = aim
                }
            }
            if case .clear = test {
                return true
            }
            return false
        }

        /// Nil before the spell is ready, or before the charge of a spell that keeps running.
        /// It stays the same until the cast ends.
        private func releaseSeconds(
            of held: CombatFighterMagic.Hand?, in hand: SpellHand
        ) -> Float? {
            switch held?.cast.stage {
            case .held: held?.releaseSeconds ?? graphReleaseSeconds(in: hand)
            case .charging where held?.item.isConcentration == true:
                held?.releaseSeconds ?? graphReleaseSeconds(in: hand)
            case .releasing, .running: held?.releaseSeconds
            default: nil
            }
        }

        private func graphReleaseSeconds(in hand: SpellHand) -> Float? {
            world.combatGraphSeconds(
                until: hand == .left ? "MLh_SpellFire_Event" : "MRh_SpellFire_Event",
                after: hand == .left ? "MLh_SpellRelease_Event" : "MRh_SpellRelease_Event",
                on: key
            )
        }

        private func store(_ cast: CombatHandCast, in hand: SpellHand) {
            owner.magics[key]?.update(hand) { $0.cast = cast }
        }

        private func change(_ hand: SpellHand, _ change: (inout CombatHandCast) -> Void) {
            owner.magics[key]?.update(hand) { change(&$0.cast) }
        }

        private func castInputs(
            _ item: CombatMagicItem, in hand: SpellHand, caster: CombatCaster, now: SituationReads
        ) -> CombatCastInputs {
            var read = CombatCastInputs(item: item)
            read.phase = caster.phases[hand] ?? .idle
            guard owner.magics[key]?.hands[hand]?.cast.needsReads == true else { return read }
            let situation = now.situation(paidBy: hand)
            read.isReady = isReady(hand)
            read.passes = CombatMagicTest.mayCast(item, in: situation)
            read.goesOn = { seconds in
                var situation = situation
                noteRestored(item, in: .hand(hand), now: now)
                situation.pauses = owner.magics[key]?.pauses ?? [:]
                return CombatMagicTest.goesOn(item, for: seconds, in: situation)
            }
            read.isInRange = now.isInRange(item)
            read.isInSight = now.sees(for: item)
            read.isNoticed = item.corpse != nil || owner.groupNotices(target.key, for: key)
            read.isNear = situation.distance < situation.radii + CombatHandCast.nearDistance
            read.isVoiceBusy = caster.voice.holdsSpell
            read.offensive = now.style.offensiveMultiplier
            read.dual = hand == .left ? dual(with: item, caster: caster) : nil
            return read
        }

        /// Only the left hand's loop rolls a dual cast, and only with one real spell in both
        /// hands.
        private func dual(
            with item: CombatMagicItem, caster: CombatCaster
        ) -> CombatDualInputs? {
            guard
                case .spell = item.item,
                let right = owner.magics[key]?.hands[.right], right.item.item == item.item
            else { return nil }
            return CombatDualInputs(
                otherPhase: caster.phases[.right] ?? .idle, otherSeconds: right.cast.runningSeconds
            )
        }

        /// The graph says so, the hands are drawn, and no attack runs. An actor with no graph,
        /// or with no such value in it, never casts.
        private func isReady(_ hand: SpellHand) -> Bool {
            guard
                owner.drawState(of: key) == .drawn,
                owner.machines[key]?.phase.isMeleeAttack != true else { return false }
            let name = hand == .left
                ? CombatGraphNames.leftCastReady : CombatGraphNames.rightCastReady
            return world.combatActorVariable(named: name, on: key)?.boolValue == true
        }

        private func carryOut(
            _ order: CombatCastOrder, item: CombatMagicItem, in hand: SpellHand,
            now: SituationReads
        ) {
            switch order {
            case let .begin(dual, orSingle):
                if dual, magic.caster(of: key)?.phases[.right] == .concentrating {
                    magic.stop(in: .right, by: key)
                    change(.right) { $0.reset() }
                }
                let starts = magic.begin(in: hand, dual: dual, by: key)
                    || dual && orSingle && magic.begin(in: hand, dual: false, by: key)
                change(hand) { starts ? $0.began() : $0.refused() }
            case .release:
                guard magic.release(in: hand, by: key) else {
                    change(hand) { $0.reset() }
                    return
                }
                noteUse(of: item, in: .hand(hand), now: now)
            case .stop:
                magic.stop(in: hand, by: key)
            }
        }
    }
}
