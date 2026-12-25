// The player's blows on a friend or an ally, counted until one too many turns it on the
// player. See docs/skyrim/scripting/condition-functions-world.md#friendly-hits.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData

extension CombatLoopRuntime {
    nonisolated struct FriendlyFire: Equatable, Sendable {
        var settings = FriendlyFireSettings.vanilla
        /// The times of the counted blows, oldest first, by actor.
        private(set) var hits: [ReferenceKey: [Double]] = [:]

        init(settings: FriendlyFireSettings = .vanilla) {
            self.settings = settings
        }

        /// Counts the player's blow on `key` at `now` seconds. True when the actor attacks
        /// the player: always for a neutral or an enemy, and for a friend or an ally once
        /// the count passes what it allows. The blow that passes it counts too.
        mutating func noteHit(
            on key: ReferenceKey, reaction: ActorReaction?, inCombat: Bool,
            ignoresFriendlyHits: Bool = false, now: Double
        ) -> Bool {
            guard var allowed = settings.allowedHits(for: reaction, inCombat: inCombat)
            else { return true }
            if ignoresFriendlyHits {
                allowed = FriendlyFireSettings.unlimited
            }
            guard allowed > 0 else { return true }
            guard allowed < FriendlyFireSettings.unlimited else {
                hits[key] = [now]
                return false
            }
            var recent = recentHits(on: key, now: now)
            if let last = recent.last, now - last < Double(settings.minimumLastHitTime) {
                return false
            }
            recent.append(now)
            hits[key] = recent
            return recent.count > allowed
        }

        /// The counted blows on `key` that are not forgotten yet.
        func recentHits(on key: ReferenceKey, now: Double) -> [Double] {
            (hits[key] ?? []).filter { now - $0 < Double(settings.hitTimer) }
        }

        /// How long ago each blow landed. An actor whose blows are all forgotten has none.
        func ages(now: Double) -> [ReferenceKey: [Double]] {
            hits.reduce(into: [:]) { ages, entry in
                ages[entry.key] = recentHits(on: entry.key, now: now).map { now - $0 }
            }
        }

        mutating func restore(_ ages: [ReferenceKey: [Double]], now: Double) {
            hits = ages.mapValues { $0.map { now - $0 }.sorted() }
        }
    }
}

extension CombatLoopRuntime {
    /// The player's recent blows on a friendly `key`, which `GetFriendHit` reads.
    public func friendlyHits(on key: ReferenceKey) -> Int {
        friendlyFire.recentHits(on: key, now: stepSeconds).count
    }

    /// The seconds since each of those blows, for a save.
    public func friendlyHitAges() -> [ReferenceKey: [Double]] {
        friendlyFire.ages(now: stepSeconds)
    }

    public func restoreFriendlyHits(_ ages: [ReferenceKey: [Double]]) {
        friendlyFire.restore(ages, now: stepSeconds)
    }

    /// The reaction that picks the limits of the player's blows on `key`. One that the player
    /// commands has the limits of an ally, unless it is a friend.
    func reactionToBlow(_ key: ReferenceKey) -> ActorReaction? {
        let reaction = world?.combatReaction(toPlayerOf: key)
        return commanders[key] == .player && reaction != .friend ? .ally : reaction
    }

    /// Whether a blow over the limit makes `key` angry with the player. A commanded actor must
    /// notice the player, and a raised corpse never gets angry.
    func mayGetAngry(_ key: ReferenceKey) -> Bool {
        guard let commander = commanders[key] else { return true }
        guard !raised.contains(key) else { return false }
        return commander != .player
            || world?.combatAwareness(of: key, toward: .player).isDetected == true
    }
}
