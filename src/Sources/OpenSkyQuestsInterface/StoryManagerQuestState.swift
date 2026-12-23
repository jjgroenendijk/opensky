// What the story manager remembers about one quest, keyed by the QUST's `ReferenceKey`:
// when each quest node last started it. The reset wait, "do all before repeating", and
// "Run Once" read it. See docs/skyrim/quests/story-manager.md#state.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldState

nonisolated public struct StoryManagerQuestState: WorldStateComponent, Sendable {
    /// `GameClock.totalGameSeconds` at the last start, by quest node.
    public private(set) var starts: [ResolvedFormID: Double]
    /// The last start by a node an older save did not name. It stands for every node.
    public private(set) var unnamedStart: Double?

    public static var componentKind: WorldStateComponentKind {
        .storyManager
    }

    public init(starts: [ResolvedFormID: Double], unnamedStart: Double? = nil) {
        self.starts = starts
        self.unnamedStart = unnamedStart
    }

    /// When `node` last started the quest, or nil when it never did.
    public func lastStart(by node: ResolvedFormID) -> Double? {
        starts[node] ?? unnamedStart
    }

    public var isEmpty: Bool {
        starts.isEmpty && unnamedStart == nil
    }

    /// Whether `hours` of game time passed since `node` last started the quest. Zero hours
    /// never blocks.
    public func hasReset(by node: ResolvedFormID, after hours: Float, now seconds: Double) -> Bool {
        guard hours > 0, let last = lastStart(by: node) else { return true }
        return seconds - last >= Double(hours) * GameClock.secondsPerHour
    }

    public func started(by node: ResolvedFormID, at seconds: Double) -> Self {
        var result = self
        result.starts[node] = seconds
        return result
    }

    public func forgetting(_ node: ResolvedFormID) -> Self {
        var result = self
        result.starts[node] = nil
        result.unnamedStart = nil
        return result
    }
}

nonisolated extension WorldStateComponentKind {
    /// A story-manager start record. Keyed by the QUST base record, which is in no cell.
    public static let storyManager = Self(
        rawValue: "storyManager", order: 23, affectsCellBuild: false
    )
}
