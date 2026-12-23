// What the story manager keeps in a save: the events that wait for their walk, and whether
// the start-game pass of the new game is done (docs/skyrim/quests/story-manager.md#state).

public import OpenSkyConditions
public import OpenSkyWorldState

/// One event in the story queue, by the number that a waiting script knows it by.
nonisolated public struct QueuedStoryEvent: Hashable, Sendable {
    public var number: UInt64
    public var event: StoryEventData

    public init(number: UInt64, event: StoryEventData) {
        self.number = number
        self.event = event
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(number)
    }
}

/// Stored on the player, so a new game clears it with the rest of the world.
nonisolated public struct StoryManagerState: WorldStateComponent, Hashable, Sendable {
    /// `AFAV` events, which go before every other event. Oldest first.
    public var priorityEvents: [QueuedStoryEvent] = []
    public var events: [QueuedStoryEvent] = []
    /// The number of the newest event.
    public var newestNumber: UInt64 = 0
    public var isNewGamePassDone = false

    public static var componentKind: WorldStateComponentKind {
        .storyManagerState
    }

    public init() {}
}

nonisolated extension WorldStateComponentKind {
    public static let storyManagerState = Self(
        rawValue: "storyManagerState", order: 59, affectsCellBuild: false
    )
}
