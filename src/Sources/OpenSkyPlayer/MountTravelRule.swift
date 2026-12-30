// Which horse comes along on a fast travel, and where it goes. Pure.
// See docs/skyrim/world/mount-travel.md.

import Foundation
public import OpenSkyFormatsESM

nonisolated public struct MountTravelFacts: Equatable, Sendable {
    public var riddenMount: ReferenceKey?
    /// The player's last ridden horse, while it lives and the player may use it.
    public var lastHorse: ReferenceKey?
    /// The worldspace the last horse stands in; nil in an interior.
    public var lastHorseWorldspace: String?
    /// The worldspace the player leaves; nil in an interior.
    public var start: String?
    public var destination: String
    /// The location of the arrival point names a horse marker.
    public var hasHorseMarker: Bool

    public init(start: String?, destination: String, hasHorseMarker: Bool) {
        self.start = start
        self.destination = destination
        self.hasHorseMarker = hasHorseMarker
    }
}

nonisolated public struct MountTravelPlan: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        /// The horse marker of the arrival's location.
        case marker
        /// To the right of the arrival point.
        case beside
    }

    public struct HorseMove: Equatable, Sendable {
        public let horse: ReferenceKey
        public let place: Place

        public init(horse: ReferenceKey, place: Place) {
            self.horse = horse
            self.place = place
        }
    }

    /// The ridden mount goes to the arrival point and the ride goes on.
    public var ridesOn = false
    /// A horse the player does not ride on, which moves by itself.
    public var horseMove: HorseMove?

    public init(ridesOn: Bool = false, horseMove: HorseMove? = nil) {
        self.ridesOn = ridesOn
        self.horseMove = horseMove
    }
}

nonisolated public enum MountTravelRule {
    /// Units between the arrival point and a horse without a marker.
    static let besideDistance: Float = 128

    public static func plan(_ facts: MountTravelFacts) -> MountTravelPlan {
        let isSameSpace = facts.lastHorseWorldspace.map { $0 == facts.destination }
            ?? (facts.start == facts.destination)
        guard let ridden = facts.riddenMount else {
            guard facts.start != nil else { return MountTravelPlan() }
            return MountTravelPlan(
                horseMove: move(facts.lastHorse, facts: facts, isSameSpace: isSameSpace)
            )
        }
        guard isSameSpace else {
            return MountTravelPlan(horseMove: move(
                facts.lastHorse ?? ridden, facts: facts, isSameSpace: false
            ))
        }
        let other = facts.lastHorse == ridden ? nil : facts.lastHorse
        return MountTravelPlan(
            ridesOn: true, horseMove: move(other, facts: facts, isSameSpace: true)
        )
    }

    private static func move(
        _ horse: ReferenceKey?, facts: MountTravelFacts, isSameSpace: Bool
    ) -> MountTravelPlan.HorseMove? {
        guard let horse, facts.hasHorseMarker || isSameSpace else { return nil }
        return MountTravelPlan.HorseMove(
            horse: horse, place: facts.hasHorseMarker ? .marker : .beside
        )
    }

    /// The place to the right of a player at `position` who looks along `heading`.
    public static func placeBeside(_ position: SIMD3<Float>, heading: Float) -> SIMD3<Float> {
        position + SIMD3(cos(heading), -sin(heading), 0) * besideDistance
    }
}
