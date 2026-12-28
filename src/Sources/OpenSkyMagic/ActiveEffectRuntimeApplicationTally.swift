// What one magic item's application did to one target, which the player's
// "resisted" notices read. See docs/skyrim/magic/active-effects.md#hit-notices.

extension ActiveEffectRuntime {
    /// Entries that acted, entries the target refused, and the refusals of a level cap.
    nonisolated public struct ApplicationTally: Equatable, Sendable {
        public var landed = 0
        public var refused = 0
        /// Entries skipped because their conditions failed or their effect did not resolve.
        public var skipped = 0
        /// What became of each entry, in order: `landed`, `unresolved`,
        /// `effectConditions`, `entryConditions`, or the plan or refusal reason.
        public var outcomes: [String] = []
        /// Entries refused because the target's level is above the cap.
        public var levelCapRefusals = 0
        /// Entries OpenSky does not carry out. The game tries them, so they count as tried.
        public var unimplemented = 0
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

        mutating func skip(_ outcome: String) {
            skipped += 1
            outcomes.append(outcome)
        }

        mutating func note(_ reason: MagicEffectPlanFailure) {
            refused += 1
            outcomes.append("refused: \(reason)")
            if case .aboveLevelCap = reason {
                levelCapRefusals += 1
            }
        }
    }
}
