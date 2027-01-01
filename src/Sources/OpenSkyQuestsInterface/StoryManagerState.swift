// What the story manager keeps in a save: the events that wait for their walk, and whether
// the start-game pass of the new game is done (docs/skyrim/quests/story-manager.md#state).

public import OpenSkyConditions
public import OpenSkyWorldState

/// One event in the story queue, by the number that a waiting script knows it by.
nonisolated public struct QueuedStoryEvent: Equatable, Sendable {
    public var number: UInt64
    public var event: StoryEventData
    /// Its place in the priority line, which counts with `QuestStartState.order`.
    public var order: UInt32

    public init(number: UInt64, event: StoryEventData, order: UInt32 = 0) {
        self.number = number
        self.event = event
        self.order = order
    }
}

/// Stored on the player, so a new game clears it with the rest of the world.
nonisolated public struct StoryManagerState: WorldStateComponent, Equatable, Sendable {
    /// `AFAV` events, and events whose fill was thrown away. They go before every other event.
    public var priorityEvents: [QueuedStoryEvent] = []
    public var events: [QueuedStoryEvent] = []
    /// The number of the newest event.
    public var newestNumber: UInt64 = 0
    public var isNewGamePassDone = false

    public static var componentKind: WorldStateComponentKind {
        .storyManagerState
    }

    public init() {}

    public mutating func remove(_ number: UInt64) {
        priorityEvents.removeAll { $0.number == number }
        events.removeAll { $0.number == number }
    }

    /// Moves one event to the back of the priority line.
    public mutating func sendToBack(_ number: UInt64, order: UInt32) {
        guard var event = (priorityEvents + events).first(where: { $0.number == number })
        else { return }
        remove(number)
        event.order = order
        priorityEvents.append(event)
    }
}

nonisolated extension WorldStateComponentKind {
    public static let storyManagerState = Self(
        rawValue: "storyManagerState", order: 59, affectsCellBuild: false
    )
}
