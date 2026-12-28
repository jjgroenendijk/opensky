// Scene playback over `WorldStateStore`: start, stop, and advance phases. A phase
// starts when its start conditions pass and ends when the actions that end in it
// are done or its completion conditions pass (<https://ck.uesp.net/wiki/Category:Scenes>).
// Rules and what is not done: docs/skyrim/dialogue/scenes.md.

import Foundation
public import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// What a conversation scene asks about its two partners.
@MainActor
public protocol SceneConversationPairs {
    /// Brings the two together before the first phase. Asked each tick. True once the walker
    /// has come to the other.
    func meet(_ first: ReferenceKey, _ second: ReferenceKey) -> Bool
    /// Indoors the two stand less than 90 units apart in height.
    func areLevel(_ first: ReferenceKey, _ second: ReferenceKey) -> Bool
    /// Nobody walks for the scene of this first partner
    /// (docs/skyrim/dialogue/conversation-scenes.md#a-refused-walk).
    func isWalkRefused(_ first: ReferenceKey) -> Bool
    /// The scene of the two ended, also before it began.
    func ended(_ first: ReferenceKey, _ second: ReferenceKey)
}

/// What the scene runtime asks of the running session.
@MainActor
public protocol SceneHost: AnyObject {
    /// Seconds a selected line takes to say, or nil while its voice file loads.
    func lineDuration(of info: TopicInfo, speaker: ReferenceKey) -> Float?
    /// Whether `speaker` stands near enough to the listener to start the line. A line that
    /// starts too far away has no audio and no length.
    func isInVoiceRange(of info: TopicInfo, speaker: ReferenceKey) -> Bool
    /// Stops the quest, for a scene flagged to stop its quest on end.
    func stopQuest(_ quest: FormID)
    /// Gives `actor` the action's packages ahead of its schedule, or keeps them.
    /// Called again each tick while the action runs, so a loaded save picks them up.
    func runScenePackages(
        _ packages: [FormID], actor: ReferenceKey, owner: ScenePackageOwner
    ) -> ScenePackageState
    /// Something put other packages in the place of the ones `owner` gave the actor.
    func scenePackagesWereReplaced(actor: ReferenceKey, owner: ScenePackageOwner) -> Bool
    /// Hands `actor` back to its schedule, when `owner` still holds it.
    func releaseScenePackages(actor: ReferenceKey, owner: ScenePackageOwner)
    /// What the actor does now, for the scene actor behaviour flags.
    func sceneActorStatus(_ actor: ReferenceKey) -> SceneActorStatus
    /// The actor has a loaded body, so it can walk to a partner and face it.
    func hasLoadedBody(_ actor: ReferenceKey) -> Bool
    /// The two partners of a conversation scene.
    var conversationPairs: any SceneConversationPairs { get }
    /// False while a speaker whose dialogue target is the player must turn to the player before
    /// its scene line. True at once for any other speaker.
    func sceneSpeakerFacesPlayer(_ speaker: ReferenceKey) -> Bool
    /// The package the actor runs now. Nil when it runs none.
    func currentPackage(of actor: ReferenceKey) -> FormID?
}

/// The scene action that holds an actor's packages.
nonisolated public struct ScenePackageOwner: Hashable, Sendable {
    public let scene: FormID
    public let action: UInt32

    public init(scene: FormID, action: UInt32) {
        self.scene = scene
        self.action = action
    }
}

nonisolated public enum ScenePackageState: Equatable, Sendable {
    case running
    /// The package ended, or none of the action's packages can run.
    case done
    /// The actor has no package yet, as in the first frames after a load.
    case notSimulated
}

@MainActor
public struct SceneRuntime {
    public let catalog: SceneCatalog
    /// Selection, said-state, and result scripts of dialogue actions.
    public let dialogue: DialogueRuntime
    var fragments: (any SceneFragmentDispatching)?
    weak var host: (any SceneHost)?
    let pendingLines: ScenePendingLines
    /// The playing scenes, kept until a scene state changes: a frame asks several times,
    /// and each ask scanned every scene record.
    let playingCache: RevisionCache<ScenePlayingRevision, [CatalogScene]>
    /// Scene seconds: the sum of the frame times.
    var now: Double
    /// The pause after a looping line, between the action's minimum and maximum. Tests fix it.
    var loopPause: @MainActor (ClosedRange<Float>) -> Float = {
        let stream = RandomStream(seed: 0x4C4F_4F50)
        return { stream.float(in: $0) }
    }()

    /// `fRandomSceneAgainMinTime` to `...MaxTime`: the gap a conversation scene draws as it
    /// begins, and which ends with it. Drawn through `loopPause`.
    var conversationGap: ClosedRange<Float> = 10 ... 30

    init(
        catalog: SceneCatalog,
        dialogue: DialogueRuntime,
        fragments: (any SceneFragmentDispatching)? = nil,
        host: (any SceneHost)? = nil,
        pendingLines: ScenePendingLines = ScenePendingLines(),
        playingCache: RevisionCache<ScenePlayingRevision, [CatalogScene]> = RevisionCache(),
        now: Double = 0
    ) {
        self.catalog = catalog
        self.dialogue = dialogue
        self.fragments = fragments
        self.host = host
        self.pendingLines = pendingLines
        self.playingCache = playingCache
        self.now = now
    }

    var store: WorldStateStore {
        dialogue.store
    }

    public func state(of id: FormID) -> SceneRuntimeState? {
        catalog.scene(id).flatMap { store.component(SceneRuntimeState.self, for: $0.key) }
    }

    public func isPlaying(_ id: FormID) -> Bool {
        state(of: id) != nil
    }

    /// Playing scenes in FormID order.
    public func playingScenes() -> [CatalogScene] {
        let revision = ScenePlayingRevision(
            store: ObjectIdentifier(store), scenes: store.revision(of: [.scene])
        )
        return playingCache.value(for: revision) {
            catalog.all.filter { store.component(SceneRuntimeState.self, for: $0.key) != nil }
        }
    }

    /// Marks the scene as playing. The next ticks hold its actors, send its begin fragment,
    /// and test phase 1. A playing scene is left as it is.
    @discardableResult
    public func start(_ id: FormID) throws -> [SceneEvent] {
        try start(id, isForced: false)
    }

    func start(_ id: FormID, isForced: Bool) throws -> [SceneEvent] {
        guard let entry = catalog.scene(id) else { throw SceneError.unknownScene(id) }
        guard dialogue.isRunning(quest: entry.quest) else {
            throw SceneError.questNotRunning(entry.quest ?? FormID(0))
        }
        guard store.component(SceneRuntimeState.self, for: entry.key) == nil else { return [] }
        var state = SceneRuntimeState()
        state.isForced = isForced
        var playback = Playback(runtime: self, entry: entry, state: state, isNew: true)
        playback.note(.began)
        return playback.finish()
    }

    /// Asks a playing scene to stop: its end fragment runs now, and the next tick stops it.
    @discardableResult
    public func stop(_ id: FormID, reason: SceneEndReason = .stopped) -> [SceneEvent] {
        guard
            let entry = catalog.scene(id),
            let state = store.component(SceneRuntimeState.self, for: entry.key)
        else {
            return []
        }
        var playback = Playback(runtime: self, entry: entry, state: state, isNew: false)
        playback.end(reason)
        return playback.finish()
    }

    /// One frame of every playing scene, in two passes: first the starts, the pauses, and
    /// the final stops, then the phase work. A scene whose quest stopped ends at once.
    func tick() -> [SceneEvent] {
        advance(playingScenes())
    }

    /// Advances only the scenes in `ids` that play, in the same FormID order as `tick()`.
    /// A caller that knows which scenes play skips the scan of the whole catalog.
    public func tick(scenes ids: Set<FormID>) -> [SceneEvent] {
        advance(ids.sorted { $0.rawValue < $1.rawValue }.compactMap { catalog.scene($0) })
    }

    private func advance(_ entries: [CatalogScene]) -> [SceneEvent] {
        pendingLines.beginFrame(now: now)
        return pass(over: entries) { playback, isQuestRunning in
            if isQuestRunning {
                playback.startPass()
            } else {
                playback.endAtOnce(.questStopped)
            }
        } + pass(over: entries) { playback, isQuestRunning in
            if isQuestRunning {
                playback.phasePass()
            }
        }
    }

    private func pass(
        over entries: [CatalogScene], _ step: (inout Playback, _ isQuestRunning: Bool) -> Void
    ) -> [SceneEvent] {
        var events: [SceneEvent] = []
        for entry in entries {
            guard let state = store.component(SceneRuntimeState.self, for: entry.key)
            else { continue }
            var playback = Playback(runtime: self, entry: entry, state: state, isNew: false)
            step(&playback, dialogue.isRunning(quest: entry.quest))
            events += playback.finish()
        }
        return events
    }

    /// Starts the scenes of `quest` flagged to begin on quest start.
    public func questDidStart(_ quest: FormID) -> [SceneEvent] {
        catalog.scenes(ofQuest: quest)
            .filter { $0.scene.flags.contains(.beginOnQuestStart) }
            .flatMap { element in attempt { try start(element.formID) } ?? [] }
    }
}

/// Which store, at which scene-state revision, a cached list of playing scenes reflects.
public struct ScenePlayingRevision: Hashable, Sendable {
    let store: ObjectIdentifier
    let scenes: UInt64
}
