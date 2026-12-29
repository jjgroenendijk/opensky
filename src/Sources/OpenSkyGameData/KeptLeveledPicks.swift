// What the leveled lists of one placed reference gave when they rolled. The reference
// keeps it until its cell resets (docs/skyrim/items/leveled-lists.md#leveled-actors).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The answer to each request one owner's lists got. A list asked twice with one count
/// answers the same, because one owner's roll has one seed.
nonisolated public struct KeptLeveledPicks: Hashable, Sendable {
    public struct Request: Hashable, Sendable {
        public let list: FormID
        public let count: Int32

        public init(list: FormID, count: Int32) {
            self.list = list
            self.count = count
        }
    }

    public private(set) var answers: [Request: [LeveledPick]]

    public init(answers: [Request: [LeveledPick]] = [:]) {
        self.answers = answers
    }

    public var isEmpty: Bool {
        answers.isEmpty
    }

    /// An empty answer is kept too: the list's chance none gave nothing.
    public mutating func keep(_ picks: [LeveledPick], of list: FormID, count: Int32) {
        answers[Request(list: list, count: count)] = picks
    }

    func answer(of list: FormID, count: Int32) -> [LeveledPick]? {
        answers[Request(list: list, count: count)]
    }

    public static func == (left: Self, right: Self) -> Bool {
        left.answers == right.answers
    }

    /// Only the size, because each memo lookup of a frame hashes this value.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(answers.count)
    }
}

/// What a placed reference keeps of its leveled roll until its cell resets.
nonisolated public struct FrozenLeveledRoll: Hashable, Sendable {
    /// Nil rolls at the live level.
    public var playerLevel: Int?
    /// Empty when only the level is known, as in a save without the picks.
    public var picks: KeptLeveledPicks

    /// The race a script gave the actor, in place of its record's.
    public var race: FormID?

    public init(
        playerLevel: Int?, picks: KeptLeveledPicks = KeptLeveledPicks(), race: FormID? = nil
    ) {
        self.playerLevel = playerLevel
        self.picks = picks
        self.race = race
    }
}

nonisolated extension ActorTemplateResolver {
    /// Keeps the `LVLN` entries that the template chain of `base` takes in this roll.
    public func keepLeveledHops(of base: FormID, in kept: inout KeptLeveledPicks) {
        guard let (_, chain) = attempt({ try resolveChain(base: base) }) else { return }
        let roll = roll(for: base)
        for case let .leveled(list, _) in chain {
            guard
                let record = leveledActors[list.rawValue],
                let entry = leveling.actorEntry(record, roll: roll)
            else { continue }
            kept.keep([LeveledPick(entry: entry, count: 1)], of: list, count: 1)
        }
    }
}
