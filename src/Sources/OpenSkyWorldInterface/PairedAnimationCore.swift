import Foundation
import OpenSkyBehavior
public import OpenSkyFormatsESM

/// One paired animation in progress.
nonisolated public struct PairedAnimationPlay: Equatable, Sendable {
    /// The actor that started it, such as the killer.
    public let lead: ReferenceKey
    /// The other actor, such as the victim.
    public let partner: ReferenceKey
    /// The `IDLE` that started it, by editor ID.
    public let idle: String
    /// The same `IDLE` by plugin name, for a save; nil for a pair no `IDLE` started.
    public var idleID: ResolvedFormID?
    /// The `IDLE`'s event, which the lead's graph got.
    public let event: String
    public let start: Float
    /// False when the partner's graph did not take the event, so only the lead plays.
    public package(set) var partnerTookEvent = true
    /// Where the partner stood when the pair started.
    public package(set) var partnerStart: PairedActorPose?
    /// The actor that walks to the other's mark: the partner, unless only its
    /// generator has the lead flag. Nil until the graphs show their generators.
    public package(set) var mover: ReferenceKey?
    /// Where each actor's half of the clip starts, worked out once both graphs run their clip.
    public package(set) var marks: [ReferenceKey: PairedActorPose] = [:]
    /// True for a rider and its mount: the ride places the rider, not the pair.
    package var isRide = false
    /// Where the mover stood when the roles were chosen; it moves from here to the mark.
    public package(set) var moverStart: PairedActorPose?
    /// True once the mover stands on the mark: the synchronized clips then play.
    public package(set) var isAtMark = false
    /// The real-time clock when the last actor joined the pair, for the mark wait.
    public package(set) var joinedRealSeconds: Double?
    /// How much of its clip each actor's generator had played, at the last update.
    package var clipProgress: [ReferenceKey: Float] = [:]
    /// True once an update ran without the partner's graph showing a synchronized clip.
    package var waitedForMark = false
    /// The actors whose graphs have run their synchronized clip in this pair.
    package var synchronizedActors: Set<ReferenceKey> = []

    public init(
        lead: ReferenceKey, partner: ReferenceKey, idle: String, event: String, start: Float
    ) {
        self.lead = lead
        self.partner = partner
        self.idle = idle
        self.event = event
        self.start = start
    }

    public func involves(_ actor: ReferenceKey) -> Bool {
        lead == actor || partner == actor
    }
}

/// Where one actor of a pair stands: its feet, and its heading in radians about z.
nonisolated public struct PairedActorPose: Equatable, Sendable {
    public let feet: SIMD3<Float>
    public let heading: Float

    public init(feet: SIMD3<Float>, heading: Float) {
        self.feet = feet
        self.heading = heading
    }
}
