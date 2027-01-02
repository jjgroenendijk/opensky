// Who fights and who casts during a regeneration step, and the pause each value
// keeps after it was damaged. See docs/skyrim/progression/actor-value-store.md, "Regeneration".

import Foundation
import OpenSkyFormatsESM
public import OpenSkyGameData

/// What one holder is doing while it regenerates.
public struct RegenerationSituation {
    public var isInCombat: Bool
    public var isCasting: Bool
    public var isSprinting = false
    /// The bleedout refill then gives the health
    /// (docs/skyrim/physics/bleedout.md#essential-actor-down).
    public var isBleedingOut = false
    /// An essential or protected NPC.
    public var isUnkillable = false
    /// The perk entry point `Modify Recovered Health`.
    public var healthPerks: (Float) -> Float = { $0 }
    /// The part of a maximum that does not count for the player, such as a Fortify spell.
    public var uncounted: (ActorValueKind) -> Float = { _ in 0 }

    public static let calm = Self(isInCombat: false, isCasting: false)

    public init(isInCombat: Bool, isCasting: Bool) {
        self.isInCombat = isInCombat
        self.isCasting = isCasting
    }
}

/// Seconds left before each damaged value regenerates again. Not saved: a load
/// starts every value regenerating at once.
@MainActor
final class RegenerationDelays {
    /// The game's own limit in seconds.
    static let longest: Float = 5

    private var remaining: [ReferenceKey: ActorValues] = [:]

    func pause(_ kind: ActorValueKind, of key: ReferenceKey, for seconds: Float) {
        guard seconds.isFinite, seconds > 0 else { return }
        var values = remaining[key] ?? .zero
        values[kind] = max(values[kind], min(seconds, Self.longest))
        remaining[key] = values
    }

    func end(_ kind: ActorValueKind, of key: ReferenceKey) {
        remaining[key]?[kind] = 0
    }

    func seconds(_ kind: ActorValueKind, of key: ReferenceKey) -> Float {
        remaining[key]?[kind] ?? 0
    }

    func isPaused(_ kind: ActorValueKind, of key: ReferenceKey) -> Bool {
        (remaining[key]?[kind] ?? 0) > 0
    }

    func hasPause(_ key: ReferenceKey) -> Bool {
        remaining[key] != nil
    }

    /// `frozen` is a value whose pause does not run down, as magicka's while casting.
    func advance(_ key: ReferenceKey, by seconds: Float, frozen: ActorValueKind? = nil) {
        guard var values = remaining[key] else { return }
        // A small slack, so thirty 1/60 s steps end a 0.5 s pause despite rounding.
        for kind in ActorValueKind.allCases where kind != frozen {
            let left = values[kind] - seconds
            values[kind] = left > 1e-4 ? left : 0
        }
        remaining[key] = values == .zero ? nil : values
    }
}
