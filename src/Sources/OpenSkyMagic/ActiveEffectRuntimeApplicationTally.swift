// What one magic item's application did to one target, which the player's
// "resisted" notices read. See docs/skyrim/magic/active-effects.md#hit-notices.

public import OpenSkyFormatsESM

extension ActiveEffectRuntime {
    /// Entries that acted, entries the target refused, and the refusals of a level cap.
    nonisolated public struct ApplicationTally: Equatable, Sendable {
        public var landed = 0
        public var refused = 0
        /// Entries skipped because their conditions failed or their effect did not resolve.
        public var skipped = 0
        /// What became of each entry, in order: `landed`, `renewed`, `unresolved`,
        /// `effectConditions`, `entryConditions`, or the plan or refusal reason.
        public var outcomes: [String] = []
        /// Entries refused because the target's level is above the cap.
        public var levelCapRefusals = 0
        /// Entries OpenSky does not carry out. The game tries them, so they count as tried.
        public var unimplemented = 0
        /// The magic effects that started, and those that were renewed, refused, or stored
        /// asleep.
        private var started: Set<ReferenceKey> = []
        private var hidden: Set<ReferenceKey> = []
        /// The magic effects that play no sound, shader, or art for this application.
        public var unseen: Set<ReferenceKey> {
            hidden.subtracting(started)
        }

        /// The sequence the first effect of this application takes.
        var firstSequence: UInt64 = 0

        /// The target refused every entry tried on it, and there was at least one.
        public var refusedAll: Bool {
            refused > 0 && landed == 0 && unimplemented == 0
        }

        public init() {}

        static func beginning(at sequence: UInt64) -> Self {
            var tally = Self()
            tally.firstSequence = sequence
            return tally
        }

        mutating func noteUnimplemented(_ reason: MagicEffectPlanFailure) {
            unimplemented += 1
            outcomes.append("planSkip: \(reason)")
        }

        mutating func renew(_ effect: ReferenceKey) {
            landed += 1
            outcomes.append("renewed")
            hide(effect)
        }

        mutating func show(_ effect: ReferenceKey) {
            started.insert(effect)
        }

        mutating func hide(_ effect: ReferenceKey) {
            hidden.insert(effect)
        }

        mutating func skip(_ outcome: String, of effect: ReferenceKey? = nil) {
            effect.map { hide($0) }
            skipped += 1
            outcomes.append(outcome)
        }

        mutating func note(_ reason: MagicEffectPlanFailure, of effect: ReferenceKey) {
            hide(effect)
            refused += 1
            outcomes.append("refused: \(reason)")
            if case .aboveLevelCap = reason {
                levelCapRefusals += 1
            }
        }
    }
}
