// Power attacks and bashes: which start event a press raises, what it costs,
// and how it changes the hit. See docs/skyrim/combat/melee-damage.md, "Power attacks and bashes".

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
            deltaTime: forced ? MeleeHold.powerAttackDelay : intent.deltaTime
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
            if pay(for: kind, direction: direction, world: world) {
                start(kind, direction: direction, world: world)
            } else {
                start(kind.isBash ? .bash : .normal, direction: direction, world: world)
            }
        case let .repeated(kind):
            // The press already had its plain attack, so an unpaid repeat starts nothing.
            if pay(for: kind, direction: direction, world: world) {
                start(kind, direction: direction, world: world)
            }
        }
    }

    /// The swing in progress, as the perk terms read it.
    func blow(world: any MeleeCombatWorld, weapon: MeleeWeaponProfile) -> CombatBlow {
        CombatBlow(
            attacker: world.meleeAttacker.key,
            weapon: weapon.weapon,
            handType: weapon.handType,
            kind: strikeKind,
            baseDamage: weapon.damage
        )
    }

    /// CK wiki "Perk Entry Point", Set Sweep Attack: without the perk a swing strikes
    /// the nearest actor once.
    func struck(_ hits: [MeleeHit], world: any MeleeCombatWorld) -> [MeleeHit] {
        guard
            let nearest = hits.first, !world.meleeSweeps(blow(world: world, weapon: strikeWeapon))
        else { return hits }
        return hitThisSwing.isEmpty ? [nearest] : []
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

    /// A bash costs its stamina at the start; with too little the press does nothing.
    private func start(
        _ kind: MeleeStrikeKind, direction: MeleePowerDirection, world: any MeleeCombatWorld
    ) {
        guard let event = startEvent(kind, direction: direction, world: world) else { return }
        if
            kind == .bash,
            !world.payMeleeStamina(
                powerAttacks.bashStamina * staminaMultiplier(kind, direction, world)
            )
        {
            return
        }
        strikeKind = kind
        strikeHand = pendingHand
        powerDirection = kind == .power ? direction : nil
        strikeAttack = world.meleeAttackData(event: event)
        if startsKillMove(world: world) {
            return
        }
        if kind == .power {
            hold.startedPowerAttack(coolDown: powerAttacks.coolDown)
        }
        world.raiseCombatEvent(event, on: nil)
    }

    /// UESP "Skyrim:Combat": with less than one point of stamina a held press
    /// plays the plain attack instead. A power bash also needs the Power Bash perk.
    private func pay(
        for kind: MeleeStrikeKind, direction: MeleePowerDirection, world: any MeleeCombatWorld
    ) -> Bool {
        // An attack that no idle starts costs nothing; `start` then drops it.
        guard startEvent(kind, direction: direction, world: world) != nil else { return true }
        let multiplier = staminaMultiplier(kind, direction, world)
        return switch kind {
        case .power:
            world.payMeleeStamina(strikeWeapons(for: pendingHand).reduce(0) { cost, swung in
                cost + world.meleePowerAttackStamina(
                    powerAttacks.powerAttackStamina(weight: swung.weight), weapon: swung.weapon
                )
            } * multiplier)
        case .powerBash:
            world.canPowerBash()
                && world.payMeleeStamina(powerAttacks.powerBashStamina * multiplier)
        case .normal, .bash:
            true
        }
    }

    private func startEvent(
        _ kind: MeleeStrikeKind, direction: MeleePowerDirection, world: any MeleeCombatWorld
    ) -> String? {
        startEvent(kind, direction: direction, isSneaking: world.meleeAttacker.isSneaking)
    }

    /// The `ATKD` stamina multiplier of the attack `kind` starts, 1 without attack data.
    private func staminaMultiplier(
        _ kind: MeleeStrikeKind, _ direction: MeleePowerDirection, _ world: any MeleeCombatWorld
    ) -> Float {
        let multiplier = startEvent(kind, direction: direction, world: world)
            .flatMap { world.meleeAttackData(event: $0) }?
            .staminaMultiplier ?? 1
        return multiplier.isFinite ? max(0, multiplier) : 1
    }
}

/// What a bash strikes with: the shield's base rating, or the weapon's base damage
/// without a shield, and the basher's Block skill.
nonisolated struct BashSource: Equatable, Sendable {
    var weaponDamage: Float
    var shieldRating: Float?
    var blockSkill: Float
}

/// Bash damage, from UESP "Skyrim:Block": half the weapon's base damage or the
/// shield's base rating, times a factor the Block skill moves between two settings.
nonisolated enum MeleeBash: Sendable {
    static func damage(
        _ source: BashSource, isPlayer: Bool, isPower: Bool, settings: PowerAttackSettings
    ) -> Float {
        let range = source.shieldRating == nil ? settings.weaponBash : settings.shieldBash
        let raw = source.shieldRating ?? source.weaponDamage
        let base = raw.isFinite ? max(0, raw) : 0
        let power = isPower ? PowerAttackSettings.powerBashMultiplier : 1
        let factor = range.factor(blockSkill: source.blockSkill, isPlayer: isPlayer)
        return base * 0.5 * factor * power
    }
}

extension MeleeSwingDamage {
    /// The hit of the swing in progress, with its power or bash terms.
    func resolveDamage(
        on target: ReferenceKey, weapon: MeleeWeaponProfile, world: any MeleeCombatWorld
    ) -> MeleeDamageResult {
        var strike = world.meleeStrike(owner.blow(world: world, weapon: weapon), on: target)
        if owner.strikeKind == .power {
            strike.powerMultiplier *= 1 + owner.powerAttacks.damageBonus
        }
        var swing = weapon
        if owner.strikeKind.isBash {
            let source = world.meleeBashSource()
            swing = weapon.dealing(damage: strike.bashMultiplier * MeleeBash.damage(
                BashSource(
                    weaponDamage: weapon.damage,
                    shieldRating: source.shieldRating,
                    blockSkill: source.blockSkill
                ),
                isPlayer: true,
                isPower: owner.strikeKind == .powerBash,
                settings: owner.powerAttacks
            ))
        }
        return MeleeDamage.resolve(
            weapon: swing,
            block: world.meleeBlock(of: target),
            settings: owner.settings,
            blockSkill: world.meleeBlockSkill(of: target),
            isPowerAttack: owner.strikeKind.isPowerAttack,
            bonusMultiplier: world.meleeBlockMultiplier(of: target),
            attackMultiplier: owner.strikeKind.isBash
                ? 1 : world.meleeAttackMultiplier(handType: weapon.handType),
            strike: strike
        )
    }
}
