// Whether the player may fast travel, and how much game time a trip costs.
// Each refusal names the game setting whose text vanilla shows.
// See docs/skyrim/ui/world-map.md.

import Foundation

nonisolated public enum FastTravelRefusal: String, Equatable, Sendable, CaseIterable {
    case hostileActorsNear = "sNoFastTravelHostileActorsNear"
    case overencumbered = "sNoFastTravelOverencumbered"
    case inAir = "sNoFastTravelInAir"
    case alarm = "sNoFastTravelAlarm"
    /// The cell or the worldspace forbids it: see `CELL DATA` 0x04 in docs/skyrim/ui/world-map.md.
    case noFastTravelHere = "sNoFastTravelCell"
    case scriptBlock = "sNoFastTravelScriptBlock"
    case undiscovered = "sNoFastTravelUndiscovered"
    case takingHealthDamage = "sFastTravelNoTravelHealthDamage"
    /// A ridden dragon flies only within its worldspace (UESP "Skyrim:Dragon Riding").
    case dragonCannotFly = "sTESVDLC2DragonUnableToFlyMessage"
}

nonisolated public struct FastTravelContext: Equatable, Sendable {
    public var hostilesNear = false
    public var overencumbered = false
    public var inAir = false
    public var alarmed = false
    public var takingHealthDamage = false
    public var locationForbidsFastTravel = false
    public var enabledByScripts = true
    public var destinationCanTravelTo = true
    public var ridingDragon = false
    /// The ridden dragon stands, is perched, or is injured.
    public var dragonCannotFly = false
    public var ridingHorse = false
    /// The map's markers lie in another worldspace than the player, such as a walled city.
    public var destinationInOtherWorldspace = false

    public init() {}
}

nonisolated public enum FastTravelRule {
    /// The first reason the trip is refused, in the game's order of checks, or nil when it is
    /// allowed. The game has no separate combat check; hostiles near covers a fight.
    public static func refusal(_ context: FastTravelContext) -> FastTravelRefusal? {
        let isRiding = context.ridingDragon || context.ridingHorse
        let dragonStays = context.ridingDragon
            && (context.destinationInOtherWorldspace || context.dragonCannotFly)
        let checks: [(Bool, FastTravelRefusal)] = [
            (!context.destinationCanTravelTo, .undiscovered),
            (context.hostilesNear && !context.ridingDragon, .hostileActorsNear),
            (context.alarmed && !context.ridingDragon, .alarm),
            (context.overencumbered && !isRiding, .overencumbered),
            (context.takingHealthDamage, .takingHealthDamage),
            (!context.enabledByScripts, .scriptBlock),
            (context.inAir, .inAir),
            (context.locationForbidsFastTravel, .noFastTravelHere),
            (dragonStays, .dragonCannotFly)
        ]
        return checks.first { $0.0 }?.1
    }

    /// The walk speed that stands in for a dragon's flight.
    public static let dragonSpeed: Float = 7000

    /// The game refuses once the carried weight passes the `CarryWeight` actor value.
    public static func isOverencumbered(carried: Float, capacity: Float?) -> Bool {
        guard let capacity else { return false }
        return carried > capacity
    }

    /// Game seconds the trip takes: the straight line walked at `walkSpeed` units per
    /// second, sped up by `fFastTravelSpeedMult`, in game time at `timeScale`. Fitted to
    /// measured trips in docs/skyrim/ui/world-map.md.
    public static func gameSeconds(
        distance: Float, walkSpeed: Float, speedMultiplier: Float, timeScale: Float
    ) -> Double {
        guard distance > 0, walkSpeed > 0, speedMultiplier > 0, timeScale > 0 else { return 0 }
        return Double(distance / (walkSpeed * speedMultiplier)) * Double(timeScale)
    }
}
