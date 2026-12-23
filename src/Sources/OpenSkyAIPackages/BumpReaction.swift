// What a bumped NPC does: after `fBumpReactionSmallDelayTime` of a small touch it says its
// bump line, plays its bump idle, and steps aside by `fBumpReactionIdealMoveDist` (never less
// than `fBumpReactionMinMoveDist`). It keeps out of its package for
// `fBumpReactionSmallWaitTimer`. See docs/skyrim/combat/bump-reactions.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

nonisolated public struct BumpReactionSettings: Equatable, Sendable {
    public var idealMoveDistance: Float = 125
    public var minMoveDistance: Float = 75
    public var delaySeconds: Float = 1
    public var waitSeconds: Float = 3

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fBumpReactionIdealMoveDist", into: &settings, \.idealMoveDistance)
        store.read("fBumpReactionMinMoveDist", into: &settings, \.minMoveDistance)
        store.read("fBumpReactionSmallDelayTime", into: &settings, \.delaySeconds)
        store.read("fBumpReactionSmallWaitTimer", into: &settings, \.waitSeconds)
        return settings
    }

    /// How far a bumped actor steps: the ideal distance, raised to the minimum.
    public var moveDistance: Float {
        let ideal = idealMoveDistance.isFinite ? idealMoveDistance : 0
        let least = minMoveDistance.isFinite ? minMoveDistance : 0
        return max(ideal, least, 0)
    }
}

/// The bumped actors and where each is in its reaction.
nonisolated public struct BumpReactions: Equatable, Sendable {
    private enum Stage: Equatable, Sendable {
        /// A small bump that has not touched the actor for long enough.
        case touching(since: Double)
        case holding(until: Double)

        var isHolding: Bool {
            if case .holding = self {
                return true
            }
            return false
        }
    }

    private var stages: [ReferenceKey: Stage] = [:]
    /// Reactions started since the last reset, for the readout.
    public private(set) var reactionCount = 0

    public init() {}

    /// Actors held out of their package by a reaction.
    var reactingActors: Set<ReferenceKey> {
        Set(stages.filter(\.value.isHolding).keys)
    }

    /// Takes this frame's contacts. A big bump reacts at once, and a small one after its
    /// delay; a small touch that ends before that is forgotten.
    public mutating func note(
        _ contacts: [BumpContact], now: Double, settings: BumpReactionSettings
    ) -> [BumpCommand] {
        let touched = Set(contacts.map(\.actor))
        stages = stages.filter { $0.value.isHolding || touched.contains($0.key) }
        let delay = Self.seconds(settings.delaySeconds)
        return contacts.flatMap { contact -> [BumpCommand] in
            switch stages[contact.actor] {
            case .holding: return []
            case let .touching(since) where !contact.isBig && now - since < delay: return []
            case nil where !contact.isBig && delay > 0:
                stages[contact.actor] = .touching(since: now)
                return []
            default: return react(to: contact, now: now, settings: settings)
            }
        }
    }

    private mutating func react(
        to contact: BumpContact, now: Double, settings: BumpReactionSettings
    ) -> [BumpCommand] {
        stages[contact.actor] = .holding(until: now + Self.seconds(settings.waitSeconds))
        reactionCount += 1
        return [
            .speak(contact.actor),
            .react(contact.actor, direction: contact.direction, isSmall: !contact.isBig),
            .move(contact.actor, to: Self.goal(of: contact, distance: settings.moveDistance))
        ]
    }

    /// Ends the reactions whose hold is over, and returns their actors.
    public mutating func advance(now: Double) -> [ReferenceKey] {
        let finished = stages.filter { entry in
            if case let .holding(until) = entry.value {
                now >= until
            } else {
                false
            }
        }.keys.sorted()
        finished.forEach { stages[$0] = nil }
        return finished
    }

    private static func seconds(_ value: Float) -> Double {
        value.isFinite ? Double(max(value, 0)) : 0
    }

    /// Drops `actor`'s reaction, such as when it starts a fight or unloads.
    mutating func cancel(_ actor: ReferenceKey) {
        stages[actor] = nil
    }

    /// A point `distance` from the actor, straight away from the player on the ground.
    static func goal(of contact: BumpContact, distance: Float) -> SIMD3<Float> {
        let offset = contact.actorFeet - contact.playerFeet
        let planar = SIMD2(offset.x, offset.y)
        let direction = simd_length(planar) > 1e-3 ? simd_normalize(planar) : SIMD2<Float>(1, 0)
        return contact.actorFeet + SIMD3(direction.x, direction.y, 0) * distance
    }
}
