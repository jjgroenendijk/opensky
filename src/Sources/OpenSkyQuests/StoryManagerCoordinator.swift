// The shell of the story manager: owns the node index, fires events, runs the
// session-start pass, and keeps the last walk for state reads. The rules live
// in `StoryManagerRuntime`. See docs/skyrim/quests/story-manager.md.

public import OpenSkyConditions
public import OpenSkyFormatsCore
public import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

/// What `StoryManagerCoordinator` reads from the running session.
@MainActor
public protocol StoryManagerWorld: AnyObject {
    /// Nil without game data.
    var questRuntime: QuestRuntime? { get }
    func conditionContext() -> ConditionContext
    /// Starts quests with their scripts. Nil: the quest runtime starts them alone.
    var questStarter: (any QuestStarting)? { get }
    /// Real seconds that only grow, for the time budget of the event queue.
    var queueClockSeconds: Double { get }
}

@MainActor
public final class StoryManagerCoordinator {
    /// Nil without game data.
    public let story: StoryManagerStore?
    public private(set) var sessionStart = SessionStartReport.empty
    /// Events fired this session, by code.
    public private(set) var firedCounts: [FourCC: Int] = [:]
    /// The newest events, oldest first, for the `state story` read.
    public private(set) var recentEvents: [StoryEventData] = []
    static let recentEventLimit = 16
    /// The newest quests a walk tried and did not start, oldest first.
    public private(set) var recentRejections: [StoryRejectedQuest] = []
    /// NPC conversations, hellos, and found bodies, which fire through this coordinator.
    public let social: SocialEventCoordinator
    let world: any StoryManagerWorld
    private struct QueuedEvent {
        let event: StoryEventData
        let answer: ((Bool) -> Void)?
    }

    /// `AFAV` events, which go before every other event, then the others. Oldest first.
    private var priorityQueue: [QueuedEvent] = []
    private var queue: [QueuedEvent] = []
    /// The real time one frame's work on the queue may take.
    static let queueBudgetSeconds = 0.002
    private var queueFrameStart = 0.0

    public init(
        world: any StoryManagerWorld, social: SocialEventCoordinator, story: StoryManagerStore?
    ) {
        self.world = world
        self.social = social
        self.story = story
    }

    public var runtime: StoryManagerRuntime? {
        guard let story, let quests = world.questRuntime else { return nil }
        return StoryManagerRuntime(
            store: quests.store,
            quests: quests,
            story: story,
            context: world.conditionContext(),
            starter: world.questStarter
        )
    }

    /// Puts one event in the queue, which the next frame walks. `answer` hears whether a
    /// quest started. `QSTR` names a start that already waits, so it is only counted.
    public func send(_ event: StoryEventData, answer: ((Bool) -> Void)? = nil) {
        if event.event == "QSTR" {
            fire(event)
            return
        }
        let queued = QueuedEvent(event: event, answer: answer)
        if event.event == "AFAV" {
            priorityQueue.append(queued)
        } else {
            queue.append(queued)
        }
    }

    public func beginQueueFrame() {
        queueFrameStart = world.queueClockSeconds
    }

    public var queueHasTime: Bool {
        world.queueClockSeconds - queueFrameStart < Self.queueBudgetSeconds
    }

    /// Events that wait for their walk.
    public var queuedEventCount: Int {
        priorityQueue.count + queue.count
    }

    /// Walks the events that wait now, one after the other, until the time of this frame is
    /// used up. An event sent by a walk waits for the next frame.
    public func walkQueue() {
        var left = queuedEventCount
        while left > 0, queueHasTime {
            let next = priorityQueue.isEmpty ? queue.removeFirst() : priorityQueue.removeFirst()
            let walk = fire(next.event)
            next.answer?(walk?.startedQuests.isEmpty == false)
            left -= 1
        }
    }

    /// Walks one event at once. Nil without a runtime, and for `QSTR`, whose quest starts with
    /// no walk of the event nodes.
    @discardableResult
    public func fire(_ event: StoryEventData) -> StoryManagerWalk? {
        firedCounts[event.event, default: 0] += 1
        recentEvents.append(event)
        if recentEvents.count > Self.recentEventLimit {
            recentEvents.removeFirst(recentEvents.count - Self.recentEventLimit)
        }
        guard event.event != "QSTR", let walk = runtime?.fire(event) else { return nil }
        for step in walk.steps {
            guard case let .questRejected(quest, reason) = step.outcome else { continue }
            recentRejections.append(StoryRejectedQuest(
                event: event.event,
                quest: quest,
                reason: reason
            ))
        }
        if recentRejections.count > Self.recentEventLimit {
            recentRejections.removeFirst(recentRejections.count - Self.recentEventLimit)
        }
        return walk
    }

    /// Starts every start-game quest that has no state yet, or whose start failed.
    @discardableResult
    public func runSessionStart() -> SessionStartReport {
        priorityQueue = []
        queue = []
        guard let quests = world.questRuntime else { return sessionStart }
        sessionStart = quests.runSessionStart(starter: world.questStarter)
        return sessionStart
    }
}
