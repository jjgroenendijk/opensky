// Turns an attack press and how long it is held into the graph event to raise:
// a swing, a power attack, a bash, or a power bash. A pure value type over the
// frame's intent; the runtime raises what it answers. See docs/skyrim/combat/melee.md.

import Foundation
public import OpenSkyCombatInterface

/// Which way the player moves when a power attack starts, which picks its clip.
nonisolated public enum MeleePowerDirection: Equatable, Sendable {
    case inPlace, forward, backward, left, right

    init(moveForward: Float, moveRight: Float) {
        if abs(moveForward) >= abs(moveRight), abs(moveForward) > 0.1 {
            self = moveForward > 0 ? .forward : .backward
        } else if abs(moveRight) > 0.1 {
            self = moveRight > 0 ? .right : .left
        } else {
            self = .inPlace
        }
    }

    /// The `0_master.hkx` event that starts this power attack.
    var eventName: String {
        switch self {
        case .inPlace: CombatGraphNames.attackPowerStartInPlace
        case .forward: CombatGraphNames.attackPowerStartForward
        case .backward: CombatGraphNames.attackPowerStartBackward
        case .left: CombatGraphNames.attackPowerStartLeft
        case .right: CombatGraphNames.attackPowerStartRight
        }
    }
}

nonisolated extension MeleePowerDirection {
    /// The left hand's power attack this way. The idles spell backward `Back`.
    var leftHandEventName: String {
        switch self {
        case .inPlace: CombatGraphNames.attackPowerStartInPlaceLeftHand
        case .forward: CombatGraphNames.attackPowerStartForwardLeftHand
        case .backward: CombatGraphNames.attackPowerStartBackLeftHand
        case .left: CombatGraphNames.attackPowerStartLeftLeftHand
        case .right: CombatGraphNames.attackPowerStartRightLeftHand
        }
    }
}

/// What a press became once it was released or held long enough.
nonisolated enum MeleeHoldOutcome: Equatable, Sendable {
    /// Released early: a swing, or a bash with the guard up.
    case tapped(MeleeStrikeKind)
    /// Held past the delay: a power attack or a power bash, still to be paid for.
    case held(MeleeStrikeKind)
    /// Still held one interval after the last power attack: the next one.
    case repeated(MeleeStrikeKind)
}

/// The hold clock of the attack button. A press waits for its release or the
/// power-attack delay, so a power attack never has to interrupt a started swing.
nonisolated struct MeleeHold: Equatable, Sendable {
    /// The INI `fInitialPowerAttackDelay`: a press held this long powers up.
    var powerAttackDelay = PowerAttackSettings.vanilla.holdDelay {
        didSet { cancel() }
    }

    /// Each later power attack of one long hold starts this long after the one before
    /// (docs/skyrim/combat/attack-input.md#power-attacks).
    static let powerAttackInterval: Float = 2
    /// A press of the other hand this soon after the first makes a dual strike
    /// (docs/skyrim/combat/attack-input.md#merging-two-presses).
    static let dualPressWindow: Float = 0.05

    private(set) var heldSeconds: Float = 0
    private(set) var coolDownLeft: Float = 0
    /// The press being timed, or nil.
    private(set) var pending: MeleeStrikeKind?
    /// The press may still become a dual press, so a release inside the window drops it.
    private(set) var waitsForDual = false
    /// The hold time the next power attack starts at.
    private var nextPowerTime = PowerAttackSettings.vanilla.holdDelay

    /// A press whose outcome is still open. After its first power attack, a press only
    /// repeats, and a new press may take its place.
    var awaitsOutcome: Bool {
        pending != nil && nextPowerTime == powerAttackDelay
    }

    /// A press with the guard down starts a swing, with it up a bash.
    mutating func pressed(asBash: Bool, waitsForDual: Bool = false) {
        self.waitsForDual = waitsForDual
        pending = asBash ? .bash : .normal
        heldSeconds = 0
        nextPowerTime = powerAttackDelay
    }

    /// The other hand's press came in time, so the wait is over.
    mutating func joinedDual() {
        waitsForDual = false
    }

    /// Forgets the press, but not the cooldown.
    mutating func cancel() {
        pending = nil
    }

    /// Advances the clock by one frame. A press answers once when released early, and once
    /// per power attack while held.
    mutating func advance(held: Bool, deltaTime: Float) -> MeleeHoldOutcome? {
        let step = deltaTime.isFinite ? max(0, deltaTime) : 0
        coolDownLeft = max(0, coolDownLeft - step)
        guard let kind = pending else { return nil }
        let isFirst = awaitsOutcome
        guard held else {
            pending = nil
            guard isFirst, !waitsForDual || heldSeconds >= Self.dualPressWindow else { return nil }
            return .tapped(kind)
        }
        heldSeconds += step
        guard heldSeconds >= nextPowerTime else { return nil }
        nextPowerTime += Self.powerAttackInterval
        if kind == .bash {
            return isFirst ? .held(.powerBash) : .repeated(.powerBash)
        }
        guard coolDownLeft > 0 else { return isFirst ? .held(.power) : .repeated(.power) }
        return isFirst ? .tapped(.normal) : nil
    }

    /// A power attack started; the next one waits `coolDown` seconds.
    mutating func startedPowerAttack(coolDown: Float) {
        coolDownLeft = coolDown.isFinite ? max(0, coolDown) : 0
    }

    mutating func reset() {
        let delay = powerAttackDelay
        self = Self()
        powerAttackDelay = delay
    }
}
