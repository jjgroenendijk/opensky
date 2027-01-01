// The quest queue in one script step: its order, and the run with no time budget after the
// player was put at a new place (docs/skyrim/quests/start-and-stop.md#the-queue).

@testable import OpenSkyConditions
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWorldQuestQueueTests {
    private let queue = OrderedStoryQueue()
    private let story: StoryBridgeStub
    private let player = MovingPlayerWorld()

    init() {
        story = StoryBridgeStub(queue: queue)
    }

    private func queuedQuest() throws -> PapyrusWorldFixture.Session {
        let session = try PapyrusQuestFixture.session(
            quest: PapyrusQuestFixture.quest(startGameEnabled: false)
        )
        session.bridge.ports.story = story
        let answer = try session.bridge.questScripts
            .requestQuestStart(for: PapyrusQuestFixture.questKey, stage: nil)
        #expect(answer == .queued)
        return session
    }

    private func isQueued(_ session: PapyrusWorldFixture.Session) -> Bool {
        (try? PapyrusQuestFixture.state(session).start.phase) == .queued
    }

    @Test func aMoveOfThePlayerRunsTheWholeQueue() throws {
        let session = try queuedQuest()
        let scripts = ScriptCoordinator(
            world: player, runtime: session.world, bridge: session.bridge
        )
        queue.orders = [100]
        scripts.advance(delta: 0)
        #expect(isQueued(session), "the player was not placed yet")
        player.playerPlacements += 1
        scripts.advance(delta: 0)
        #expect(!isQueued(session))
        #expect(queue.runsWithoutBudget == 1)
        scripts.advance(delta: 0)
        #expect(queue.runsWithoutBudget == 1)
    }

    @Test func theFirstPlacementOfANewGameRunsTheWholeQueue() throws {
        let session = try queuedQuest()
        player.playerPlacements = 1
        let scripts = ScriptCoordinator(
            world: player, runtime: session.world, bridge: session.bridge
        )
        scripts.advance(delta: 0)
        #expect(!isQueued(session))
        #expect(queue.runsWithoutBudget == 1)
    }

    @Test func aLoadIsNoMoveOfThePlayer() throws {
        let session = try queuedQuest()
        player.playerPlacements = 1
        let scripts = ScriptCoordinator(
            world: player, runtime: session.world, bridge: session.bridge
        )
        scripts.restore(instances: [], timers: [])
        scripts.advance(delta: 0)
        #expect(queue.runsWithoutBudget == 0)
    }

    @Test func aMoveWithNoStoryManagerStillStartsTheQuests() throws {
        let session = try queuedQuest()
        session.bridge.ports.story = nil
        session.bridge.questScripts.emptyQueue()
        #expect(!isQueued(session))
    }

    /// Script starts and priority events share one line.
    @Test(arguments: [(UInt32(0), true), (UInt32(2), false)])
    func theOlderEntryGoesFirst(order: UInt32, eventIsFirst: Bool) throws {
        let session = try queuedQuest()
        let start = try PapyrusQuestFixture.state(session).start.order
        #expect(start == 1)
        var wasQueued: [Bool] = []
        queue.orders = [order]
        queue.onWalk = { wasQueued.append(isQueued(session)) }
        session.bridge.questScripts.emptyQueue()
        // An event behind the end of this round waits for the next one.
        #expect(wasQueued == [eventIsFirst])
        #expect(!isQueued(session))
    }

    @Test func aWalkThatWaitsHoldsTheStartsBehindIt() throws {
        let session = try queuedQuest()
        queue.orders = [0]
        queue.walks = false
        session.bridge.questScripts.advanceQueuedStarts()
        #expect(isQueued(session))
        queue.walks = true
        session.bridge.questScripts.advanceQueuedStarts()
        #expect(!isQueued(session))
    }
}

/// A priority line that the test fills.
private final class OrderedStoryQueue: PapyrusStoryQueue {
    var orders: [UInt32] = []
    var walks = true
    var onWalk: () -> Void = {}
    private(set) var runsWithoutBudget = 0

    let queueHasTime = true
    var queuedEventCount: Int {
        orders.count
    }

    var nextPriorityOrder: UInt32? {
        orders.first
    }

    func beginQueueFrame() {}
    func dropOutrankedWalk() {}

    func walkPriorityEvent() -> Bool {
        guard walks else { return false }
        onWalk()
        orders.removeFirst()
        return true
    }

    func walkQueue() {
        while walks, !orders.isEmpty {
            _ = walkPriorityEvent()
        }
    }

    func withoutBudget(_ body: () -> Void) {
        runsWithoutBudget += 1
        body()
    }
}

private final class MovingPlayerWorld: ScriptWorld {
    let crosshairReference: FormID? = nil
    let gameClock: GameClock? = nil
    let playerLocation: ResolvedFormID?? = nil
    var playerPlacements = 0

    func referenceKey(formID _: FormID) -> ReferenceKey? {
        nil
    }

    func actorLocations() -> [ReferenceKey: ResolvedFormID?] {
        [:]
    }

    func location(ofCell _: CellSceneLocation, worldspace _: String?) -> ResolvedFormID?? {
        nil
    }
}
