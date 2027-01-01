// The left hand's and both hands' strikes: which button a press came from, when two
// presses make one dual strike, and which weapons the strike lands with.
// See docs/skyrim/combat/melee.md#the-left-hand.

import OpenSkyActorsInterface
import OpenSkyCombatInterface

extension MeleeCombatRuntime {
    /// Notes an equipment change with the weapon out, before its events go out.
    func noteHands() {
        replacedHands.note(
            left: offHand, right: weapon.handType, isOut: state.drawState.isWeaponInHand
        )
    }

    /// The left button is a level, so its press is the frame it goes down.
    func noteLeftButton(_ held: Bool) {
        if held, !wasLeftHeld {
            pendingLeftAttack = true
        }
        wasLeftHeld = held
    }

    /// After a dual press, no press counts until both buttons are up.
    func dropPressesAfterDual(_ intent: MeleeIntent) {
        guard awaitsDualRelease else { return }
        guard intent.attackHeld || intent.leftAttackHeld else {
            awaitsDualRelease = false
            return
        }
        pendingAttack = false
        pendingLeftAttack = false
    }

    /// Latches this frame's presses into the hold clock. A press is dropped rather
    /// than queued when the weapon is away: a press in a latch would fire a swing the
    /// moment the draw finished. Mid-swing it may chain. A drawn bow's button is archery's.
    func latchPresses(blocking: Bool) {
        let right = pendingAttack && !weapon.handType.isRanged
        let left = pendingLeftAttack && leftWeapon != nil
        let requested = requestedAttack
        pendingAttack = false
        requestedAttack = false
        pendingLeftAttack = false
        guard state.drawState.canAttack, queuedOutcome == nil else { return }
        if right {
            press(.right, asBash: blocking, waitsForDual: canStrikeDual && !requested)
        }
        if left {
            press(.left, asBash: false, waitsForDual: canStrikeDual)
        }
    }

    /// The second hand's press joins a press still being timed into a dual strike.
    private func press(_ hand: MeleeStrikeHand, asBash: Bool, waitsForDual: Bool) {
        guard hold.awaitsOutcome else {
            hold.pressed(asBash: asBash, waitsForDual: waitsForDual)
            pendingHand = hand
            return
        }
        if
            pendingHand != hand, pendingHand != .dual, hold.pending == .normal,
            canStrikeDual, hold.heldSeconds <= MeleeHold.dualPressWindow
        {
            pendingHand = .dual
            hold.joinedDual()
            awaitsDualRelease = true
        }
    }

    /// Both hands hold a one-handed melee weapon or nothing.
    var canStrikeDual: Bool {
        leftWeapon != nil && (weapon.handType.isOneHandedMelee || weapon.handType == .handToHand)
    }

    /// A dual press powers up only while both buttons stay down.
    func isHeld(_ intent: MeleeIntent) -> Bool {
        switch pendingHand {
        case .right: intent.attackHeld
        case .left: intent.leftAttackHeld
        case .dual: intent.attackHeld && intent.leftAttackHeld
        }
    }

    /// The event that starts `kind` with the pending hand, or nil when no attack idle of
    /// the install takes these hands. Only the right hand bashes.
    func startEvent(
        _ kind: MeleeStrikeKind, direction: MeleePowerDirection, isSneaking: Bool
    ) -> String? {
        let leftFist = leftWeapon?.handType == .handToHand
        let rightFist = weapon.handType == .handToHand
        return switch (pendingHand, kind) {
        case (.left, .power) where leftFist:
            isSneaking ? nil : CombatGraphNames.attackPowerStartUnarmedLeft
        case (.left, .power): direction.leftHandEventName
        case (.left, _):
            leftFist
                ? CombatGraphNames.attackStartUnarmedLeft : CombatGraphNames.attackStartLeftHand
        case (.dual, .power) where leftFist && rightFist:
            CombatGraphNames.attackPowerStartUnarmedDual
        case (.dual, _) where leftFist || rightFist: nil
        case (.dual, .power): CombatGraphNames.attackPowerStartDualWield
        case (.dual, _): CombatGraphNames.attackStartDualWield
        case (.right, .normal): CombatGraphNames.attackStart
        case (.right, .power): direction.eventName
        case (.right, .bash): CombatGraphNames.bashStart
        case (.right, .powerBash): CombatGraphNames.bashPowerStart
        }
    }

    /// The weapon whose reach the strike in progress has.
    var strikeWeapon: MeleeWeaponProfile {
        if let frameStrike {
            return frameStrike.weapon
        }
        return strikeHand == .left ? leftWeapon ?? weapon : weapon
    }

    /// Every weapon the strike in progress lands: both for a dual strike. A kill move weighs
    /// them together.
    var strikeWeapons: [MeleeWeaponProfile] {
        strikeWeapons(for: strikeHand)
    }

    func strikeWeapons(for hand: MeleeStrikeHand) -> [MeleeWeaponProfile] {
        hand.weapons(right: weapon, left: leftWeapon)
    }

    func resetHands() {
        strikeHand = .right
        pendingHand = .right
        pendingLeftAttack = false
        wasLeftHeld = false
        castPressed = false
        wasCastHeld = false
        awaitsDualRelease = false
    }
}

nonisolated extension CombatHandType {
    var isRanged: Bool {
        self == .bow || self == .crossbow
    }

    /// A sword, dagger, war axe, or mace: what dual wielding takes.
    var isOneHandedMelee: Bool {
        switch self {
        case .sword, .dagger, .axe, .mace: true
        default: false
        }
    }
}

nonisolated extension MeleeStrikeHand {
    /// Every weapon a strike with this hand lands, right first. Without a left weapon
    /// every strike is the right hand's.
    func weapons(right: MeleeWeaponProfile, left: MeleeWeaponProfile?) -> [MeleeWeaponProfile] {
        switch (self, left) {
        case let (.left, left?): [left]
        // The fist combo throws its punches one after the other, one per contact frame.
        case let (.dual, left?) where left.handType == .handToHand: [right]
        case let (.dual, left?): [right, left]
        default: [right]
        }
    }

    /// The hand that holds weapon `index` of `weapons(right:left:)`.
    func hand(ofWeapon index: Int) -> MeleeStrikeHand {
        self == .left || index > 0 ? .left : .right
    }
}

extension MeleeCombatRuntime {
    /// Where the swing would reach right now, for the readout and the tests.
    var currentReach: Float {
        MeleeSwing.reach(
            weapon: weapon,
            settings: settings,
            actorScale: world?.meleeAttacker.scale ?? 1,
            unarmedReach: world?.meleeAttacker.unarmedReach
        )
    }

    func clearAttackState() {
        state.clearAttack()
    }

    /// Ages the player's stagger mark, which lasts at most `fStaggerMaxDuration`.
    func advanceStagger(by seconds: Float) {
        state.ageStagger(by: seconds, limit: staggers.maxDuration)
    }

    /// Asks for a specific draw state rather than a toggle, which is what a
    /// checkbox means. A request that matches the current state does nothing.
    public func setWeaponDrawn(_ drawn: Bool) {
        guard drawn != state.drawState.isWeaponInHand else { return }
        requestWeaponToggle()
    }

    /// The player's graph was sent the recoil `event`.
    func beginRecoil(with event: String) {
        recoilEvent = event
        state.beginRecoil()
    }

    /// Follows up the last draw, sheathe, or recoil the graph refused. A refused draw is sent
    /// again (docs/skyrim/animation/actor-graphs.md#when-an-attack-may-start).
    func answerRefusals() {
        guard let world else { return }
        if state.isRecoiling, let recoilEvent, world.meleeGraphTook(recoilEvent) == false {
            state.dropRecoil()
        }
        guard
            let equipEvent, state.drawState == .drawing || state.drawState == .sheathing,
            !world.meleeAttacker.refusesActions,
            world.meleeDrawClip(after: equipEvent) == .refused
        else { return }
        raiseEquipEvents(sheathing: state.drawState == .sheathing, world: world)
    }
}
