// Steps scenes frame by frame over one store, as the session does.

@testable import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyWorldState

@MainActor
final class SceneDriver {
    /// One frame, a time a `Double` holds exactly.
    static let frame = 0.0625

    let store = WorldStateStore()
    let host = FakeSceneHost()
    let pending = ScenePendingLines()
    let scenes: [CatalogScene]
    var fragments: (any SceneFragmentDispatching)?
    var gate: Float = 0
    var now: Double = 0
    var filled = true
    var partner: ReferenceKey?
    var questStopped = false

    init(_ scenes: [CatalogScene]) {
        self.scenes = scenes
    }

    convenience init(_ scenes: CatalogScene...) {
        self.init(scenes)
    }

    func runtime() throws -> SceneRuntime {
        var runtime = try SceneFixture.runtime(
            store: store, scene: scenes[0], gate: gate, now: now, filled: filled,
            partner: partner, questStopped: questStopped, host: host, pendingLines: pending,
            others: Array(scenes.dropFirst()), fragments: fragments
        )
        runtime.loopPause = { $0.lowerBound }
        runtime.conversationGap = 6 ... 9
        return runtime
    }

    @discardableResult
    func start(_ scene: CatalogScene? = nil) throws -> [SceneStep] {
        try runtime().start((scene ?? scenes[0]).formID).map(\.step)
    }

    /// One frame.
    @discardableResult
    func tick(_ seconds: Double = SceneDriver.frame) throws -> [SceneEvent] {
        now += seconds
        return try runtime().tick()
    }

    /// The steps of the first scene, one list per frame.
    @discardableResult
    func frames(_ count: Int) throws -> [[SceneStep]] {
        try (0 ..< count).map { _ in try steps(tick()) }
    }

    /// Every step of the first scene until `stop` comes, or for `limit` frames.
    func run(until stop: SceneStep, limit: Int = 400) throws -> [SceneStep] {
        var all: [SceneStep] = []
        for _ in 0 ..< limit {
            all += try steps(tick())
            if all.contains(stop) {
                return all
            }
        }
        return all
    }

    func steps(_ events: [SceneEvent], of scene: CatalogScene? = nil) -> [SceneStep] {
        let id = (scene ?? scenes[0]).formID
        return events.filter { $0.scene == id }.map(\.step)
    }

    func state(of scene: CatalogScene? = nil) -> SceneRuntimeState? {
        store.component(SceneRuntimeState.self, for: (scene ?? scenes[0]).key)
    }
}
