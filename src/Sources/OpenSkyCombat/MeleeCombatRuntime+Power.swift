// Power attacks and bashes: which start event a press raises, and what a hit frame costs.
// See docs/skyrim/combat/melee-damage.md, "Power attacks and bashes".

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics

extension MeleeCombatRuntime {
    /// Latches one held press, as if the button stayed down past the delay. What the
    /// readout's Power attack button calls; with the guard up it is a power bash.
    func requestPowerAttack() {
        pendingAttack = true
        pendingPower = true
    }

    /// Raises the start event once the press is released or held long enough.
    func resolveHold(_ intent: MeleeIntent, world: any MeleeCombatWorld) {
        let forced = pendingPower
        pendingPower = false
        if !state.drawState.canAttack || weapon.handType.isRanged {
            hold.cancel()
        }
        let outcome = hold.advance(
            held: isHeld(intent) || forced,
            deltaTime: forced ? hold.powerAttackDelay : intent.deltaTime
        )
        if let outcome {
            queuedOutcome = outcome
        }
        // Mid-swing, a press waits for the combo window, so the graph takes the
        // start event. It is dropped when the swing ends first.
        guard
            let queued = queuedOutcome,
            !state.attackPhase.isAttacking || state.isChainWindowOpen
        else { return }
        queuedOutcome = nil
        let direction = MeleePowerDirection(
            moveForward: intent.moveForward, moveRight: intent.moveRight
        )
        switch queued {
        case let .tapped(kind):
            start(kind, direction: direction, world: world)
        case let .held(kind):
            if canStart(kind, direction: direction, world: world) {
                start(kind, direction: direction, world: world)
            } else {
                start(kind.isBash ? .bash : .normal, direction: direction, world: world)
            }
        case let .repeated(kind):
            // The press already had its plain attack, so a repeat without stamina starts nothing.
            if canStart(kind, direction: direction, world: world) {
                start(kind, direction: direction, world: world)
            }
        }
    }

    /// The swing in progress, as the perk terms read it.
    func blow(world: any MeleeCombatWorld, weapon: MeleeWeaponProfile) -> CombatBlow {
        CombatBlow(
            attacker: world.meleeAttacker.key, swinging: weapon, kind: strikeKind,
            attackEvent: strikeEvent
        )
    }

    /// A bash reaches `fCombatBashReach` whatever the weapon.
    func strikeReach(of attacker: MeleeAttacker) -> Float {
        guard attacker.inKillCamera else { return baseStrikeReach(of: attacker) }
        let multiplier = powerAttacks.killCameraReachMultiplier
        return baseStrikeReach(of: attacker) *
            (multiplier.isFinite && multiplier > 0 ? multiplier : 1)
    }

    private func baseStrikeReach(of attacker: MeleeAttacker) -> Float {
        let actorScale = attacker.scale
        guard strikeKind.isBash else {
            return MeleeSwing.reach(
                weapon: strikeWeapon,
                settings: settings,
                actorScale: actorScale,
                unarmedReach: attacker.unarmedReach
            )
        }
        let scale = actorScale.isFinite && actorScale > 0 ? actorScale : 1
        return max(0, powerAttacks.bashReach) * scale
    }

    /// Without stamina a bash does nothing.
    private func start(
        _ kind: MeleeStrikeKind, direction: MeleePowerDirection, world: any MeleeCombatWorld
    ) {
        guard
            let event = startEvent(kind, direction: direction, world: world),
            kind != .bash || world.hasMeleeStamina
        else { return }
        strikeKind = kind
        strikeHand = pendingHand
        powerDirection = kind == .power ? direction : nil
        strikeAttack = world.meleeAttackData(event: event)
        strikeEvent = event
        if startsKillMove(world: world) {
            return
        }
        if kind == .power {
            hold.startedPowerAttack(coolDown: powerAttacks.coolDown)
        }
        world.raiseCombatEvent(event, on: nil)
    }

    /// Without stamina a held press plays the plain attack instead. A power bash also needs
    /// the Power Bash perk.
    private func canStart(
        _ kind: MeleeStrikeKind, direction: MeleePowerDirection, world: any MeleeCombatWorld
    ) -> Bool {
        // An attack that no idle starts needs nothing; `start` then drops it.
        guard startEvent(kind, direction: direction, world: world) != nil else { return true }
        return switch kind {
        case .power: world.hasMeleeStamina
        case .powerBash: world.canPowerBash() && world.hasMeleeStamina
        case .normal, .bash: true
        }
    }

    /// Pays for one hit frame, whether it hits or misses
    /// (docs/skyrim/combat/hit-frames.md#stamina).
    func payHitFrame() {
        guard let world else { return }
        let cost = powerAttacks.hitFrameStamina(
            strikeKind, rightHand: weapon, multiplier: strikeAttack?.staminaMultiplier ?? 1
        ) { world.meleePowerAttackStamina($0, weapon: weapon.weapon) }
        if cost > 0 {
            world.payMeleeStamina(cost)
        }
    }

    private func startEvent(
        _ kind: MeleeStrikeKind, direction: MeleePowerDirection, world: any MeleeCombatWorld
    ) -> String? {
        startEvent(kind, direction: direction, isSneaking: world.meleeAttacker.isSneaking)
    }
}

extension MeleeSwingDamage {
    /// The hit of the swing in progress with `weapon`.
    func resolveDamage(
        on target: ReferenceKey, weapon: MeleeWeaponProfile, world: any MeleeCombatWorld
    ) -> MeleeDamageResult {
        let blow = owner.blow(world: world, weapon: weapon)
        return MeleeDamage.resolve(
            weapon: weapon,
            block: world.meleeBlock(of: target),
            settings: owner.settings,
            blocker: world.meleeBlocker(of: target),
            isPowerAttack: blow.kind.isPowerAttack,
            isBareHanded: blow.isBareHanded,
            strike: world.meleeStrike(blow, on: target)
        ) { world.meleeBlockPerks($0, of: target) }
    }
}
