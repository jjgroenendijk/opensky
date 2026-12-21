// The held-back death of both actors of a kill move.
// See docs/skyrim/animation/paired-animations.md#the-player-as-the-victim.

import Foundation
public import OpenSkyFormatsESM

/// One actor's held-back death during a kill move.
nonisolated public struct KillMoveHold: Equatable, Sendable {
    /// `fBetaDeferredKillTimer`, INI section `General`.
    public static let seconds: Float = 15
    public let partner: ReferenceKey
    public var deathTried = false
    public var remaining = seconds

    public init(partner: ReferenceKey) {
        self.partner = partner
    }
}

/// What the end of a hold does with the actor.
nonisolated public enum KillMoveHoldEnd: Equatable, Sendable {
    case notHeld
    case lives
    case dies(killer: ReferenceKey?)
}

nonisolated public enum KillMoveHoldRules {
    public static let killEvent = "KillActor"
    public static let endEvent = "KillMoveEnd"

    /// A death tried during the hold goes first, with the player as killer; the partner's
    /// request behind it is dropped.
    public static func end(_ hold: KillMoveHold, on event: String) -> KillMoveHoldEnd {
        if hold.deathTried {
            return .dies(killer: .player)
        }
        return event.caseInsensitiveCompare(killEvent) == .orderedSame
            ? .dies(killer: hold.partner) : .lives
    }
}

/// A death an animation event asks for, with its killer.
nonisolated public struct KillRequest: Equatable, Sendable {
    public let killer: ReferenceKey?

    public init(killer: ReferenceKey?) {
        self.killer = killer
    }
}

nonisolated extension KillMoveHoldRules {
    /// The death `event` asks for once the hold, if any, has ended. `KillActor` on an actor
    /// with no hold, such as the executionee at the chopping block, kills it with `unheldKiller`.
    public static func request(
        after end: KillMoveHoldEnd, event: String, unheldKiller: ReferenceKey?
    ) -> KillRequest? {
        switch end {
        case let .dies(killer): KillRequest(killer: killer)
        case .lives: nil
        case .notHeld:
            event.caseInsensitiveCompare(killEvent) == .orderedSame
                ? KillRequest(killer: unheldKiller) : nil
        }
    }
}
