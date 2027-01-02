// App side of scenes and the story manager: builds the scene catalog, runs the
// session-start pass, starts quests with their scripts, ticks scenes, and turns
// deaths and location changes into story events. The rules live in the
// coordinators (docs/skyrim/dialogue/scenes.md, docs/skyrim/quests/story-manager.md).

public import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
public import OpenSkyConditions
import OpenSkyCrime
public import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `StoryWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol StoryWorldHost: AnyObject, SendableMetatype {
    var scenes: any ScenePort { get }
    var storyManager: any StoryManagerPort { get }
    var crime: any CrimePort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var followerCommandWorld: any FollowerCommandWorldPort { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var mapWorld: any MapWorldPort { get }
    var packages: any PackagePort { get }
    var runtimeState: any RuntimeStatePort { get }
    var scripts: any ScriptPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Where the scene lines read their voice files.
@MainActor
public protocol StoryVoiceFilesHost: AnyObject, SendableMetatype {
    var audioFileSystem: (any GameFileSource)? { get }
}

/// Every host a `StoryWorldAdapter` part reads, all one object.
public typealias StoryWorldHosts = StoryAmbientTalkHost &
    StoryCommentWitnessHost &
    StoryConversationPairHost & StoryPlayerActsHost & StoryPlayerDetectionHost &
    StorySceneCastHost &
    StorySceneFacingHost & StorySceneLinesHost & StoryScriptedSayHost &
    StorySocialActsHost & StorySocialSearchHost &
    StoryVoiceFilesHost & StoryWorldHost

public final class StoryWorldAdapter {
    public let game: any StoryWorldHost
    public let state = StoryPartState()
    let quests: StoryQuestStarts
    let frames: StoryFrameSteps

    public var scenes: any ScenePort {
        game.scenes
    }

    public var storyManager: any StoryManagerPort {
        game.storyManager
    }

    /// `now` is the wall clock the subtitles time their lines on.
    public init(game: some StoryWorldHosts, now: @escaping () -> Date) {
        self.game = game
        quests = StoryQuestStarts(game: game)
        frames = StoryFrameSteps(hosts: game, state: state, now: now)
    }

    public var ambientTalk: StoryAmbientTalkAdapter {
        frames.ambientTalk
    }

    public var socialSearch: StorySocialSearchAdapter {
        frames.socialSearch
    }

    public private(set) lazy var socialWorlds = SocialWorlds(socialSearch: socialSearch)

    var socialActs: StorySocialActsAdapter {
        frames.socialActs
    }

    public var sceneLines: StorySceneLinesAdapter {
        frames.sceneLines
    }

    var sceneFacing: StorySceneFacingAdapter {
        frames.sceneFacing
    }

    public var sceneCast: StorySceneCastAdapter {
        frames.sceneCast
    }

    /// Its start-up stage moves the player to the opening, so it runs last.
    /// False when the quest is missing or did not start.
    @discardableResult
    public func startOpeningQuest() -> Bool {
        quests.startOpeningQuest()
    }

    public func skipOpeningQuest(side: OpeningSkip.Side) -> Bool {
        quests.skipOpeningQuest(side: side)
    }

    /// Starts every start-game quest, then attaches scripts once and runs the start-up
    /// stages. A new game and each load run it.
    public func runSessionStart() {
        quests.runSessionStart()
    }

    /// `KILL`. The murder is settled first, so the crime status can say whether
    /// it was reported. The rank is unchanged by the death.
    public func reportDying(victim: ReferenceKey, killer: ReferenceKey?, isSilent: Bool) {
        StoryEvents(host: self).reportDying(victim: victim, killer: killer, isSilent: isSilent)
    }

    public func reportDeath(victim: ReferenceKey, killer: ReferenceKey?) {
        frames.events.reportDeath(victim: victim, killer: killer)
    }

    public var questRuntime: QuestRuntime? {
        quests.questRuntime
    }

    /// The HUD names a quest a Fail Quest stage item failed.
    func questFailed(_ quest: FormID) {
        quests.questFailed(quest)
    }

    /// A new game starts the start-game quests again over the cleared state, and its
    /// actors start at their packages' places.
    public func rerunSessionStart() {
        StoryEvents(host: self).rerunSessionStart()
    }
}

extension StoryWorldAdapter: QuestStarting {
    public func startQuest(_ quest: FormID, event: StoryEventData?) throws {
        try quests.startQuest(quest, event: event)
    }

    public func continueQuestStart(
        _ quest: FormID, event: StoryEventData, hasTime: () -> Bool
    ) throws -> Bool {
        try quests.continueQuestStart(quest, event: event, hasTime: hasTime)
    }
}

extension StoryWorldAdapter: StoryEventReporting {
    /// An event with no `L1` takes the location of its `R1`, or the player's.
    public func reportStoryEvent(_ event: StoryEventData) {
        StoryEvents(host: self).reportStoryEvent(event)
    }
}

extension StoryWorldAdapter: StoryManagerWorld {
    /// With the dialogue facts, because event nodes such as `ADIA` test voice types.
    public func conditionContext() -> ConditionContext {
        StoryEvents(host: self).conditionContext()
    }

    public var questStarter: (any QuestStarting)? {
        self
    }

    public var queueClockSeconds: Double {
        frames.now().timeIntervalSinceReferenceDate
    }
}

extension StoryWorldAdapter: SceneWorld {}

extension StoryWorldAdapter: PapyrusStoryBridge {
    public func sendStoryEvent(_ event: StoryEventData, answer: ((Bool) -> Void)?) {
        storyManager.send(event, answer: answer)
    }

    public var storyQueue: any PapyrusStoryQueue {
        storyManager
    }

    public var newestStoryEventNumber: UInt64 {
        storyManager.newestEventNumber
    }

    public func awaitStoryEvent(_ number: UInt64, answer: @escaping (Bool) -> Void) {
        storyManager.awaitEvent(number, answer: answer)
    }

    public func sayTopicLine(
        topic: FormID, speaker: ReferenceKey, speakAs: ReferenceKey?, inPlayersHead: Bool
    ) -> Bool {
        frames.scriptedSay.say(
            topic: topic, speaker: speaker, speakAs: speakAs, inPlayersHead: inPlayersHead
        )
    }

    public func dialogueTarget(of actor: ReferenceKey) -> ReferenceKey? {
        ambientTalk.dialogueTarget(of: actor)
    }

    public func startScene(_ scene: FormID, force: Bool) -> Bool {
        scenes.start(scene, force: force)
        return scenes.playing.contains(scene)
    }

    public func stopScene(_ scene: FormID) {
        scenes.stop(scene)
    }

    public func isScenePlaying(_ scene: FormID) -> Bool {
        scenes.playing.contains(scene)
    }

    public func currentScene(of reference: ReferenceKey) -> FormID? {
        scenes.scene(holding: reference)
    }
}

extension StoryWorldAdapter: StoryWorldPort {}

/// Starts quests: the opening quest, the session-start lists, and one quest with its
/// scripts and start-up stage.
final class StoryQuestStarts {
    let game: any StoryWorldHost
    /// Quests the session-start pass started, whose stages wait for one script attach.
    private var deferredStarts: [FormID]?

    init(game: any StoryWorldHost) {
        self.game = game
    }

    var scenes: any ScenePort {
        game.scenes
    }

    private var storyManager: any StoryManagerPort {
        game.storyManager
    }

    /// Its start-up stage moves the player to the opening, so it runs last.
    /// False when the quest is missing or did not start.
    @discardableResult
    func startOpeningQuest() -> Bool {
        guard let quest = questRuntime?.quests.formID(editorID: NewGameStart.openingQuest) else {
            game.hud.showNotification("New game: no \(NewGameStart.openingQuest) quest")
            return false
        }
        do {
            try startQuest(quest, event: nil)
            return true
        } catch {
            game.hud.showNotification("New game: \(NewGameStart.openingQuest) did not start")
            return false
        }
    }

    /// Starts the opening quest without its start-up stage, which would move the
    /// player, then sets the stages its quick start entry sets.
    @discardableResult
    func skipOpeningQuest(side: OpeningSkip.Side) -> Bool {
        guard
            let runtime = questRuntime, let bridge = game.scripts.bridge,
            let opening = runtime.quests.formID(editorID: NewGameStart.openingQuest),
            let openingKey = runtime.quests.key(for: opening),
            let companion = runtime.quests.formID(editorID: side.quest),
            let companionKey = runtime.quests.key(for: companion)
        else {
            game.hud.showNotification("New game: the opening quests are missing")
            return false
        }
        do {
            try runtime.startQuest(opening, event: nil)
            bridge.attachScripts(ofQuest: opening)
            _ = try bridge.setQuestStage(OpeningSkip.companionStage, for: companionKey)
            for stage in OpeningSkip.openingStages {
                _ = try bridge.setQuestStage(stage, for: openingKey)
            }
            try bridge.dropQuest(for: openingKey)
            return true
        } catch {
            game.hud.showNotification("New game: the opening could not be skipped")
            return false
        }
    }

    /// Starts every start-game quest, then attaches scripts once and runs the start-up stages.
    func runSessionStart() {
        deferredStarts = []
        storyManager.runSessionStart()
        let started = deferredStarts ?? []
        deferredStarts = nil
        game.scripts.bridge?.attachRunningQuestScripts()
        for quest in started {
            finishStart(quest)
        }
    }

    var questRuntime: QuestRuntime? {
        game.scripts.bridge?.questRuntime as? QuestRuntime
    }

    /// Sets the start-up stages through the bridge, so its fragments queue, then
    /// starts the quest's begin-on-start scenes.
    private func finishStart(_ quest: FormID) {
        if
            let runtime = questRuntime,
            let record = runtime.quests.quest(quest),
            let key = runtime.quests.key(for: quest)
        {
            for stage in record.startUpStages {
                _ = attempt { try game.scripts.bridge?.setQuestStage(stage, for: key) }
            }
        }
        scenes.questDidStart(quest)
    }

    /// The HUD names a quest a Fail Quest stage item failed. The game's own quest
    /// update banner is not built, so this is a notification.
    func questFailed(_ quest: FormID) {
        guard let record = questRuntime?.quests.quest(quest) else { return }
        let name = game.mapWorld.text(record.name) ?? record.editorID ?? "Quest"
        game.hud.showNotification("\(name) failed")
    }

    /// A start by a story event only fills the aliases here. The scripting world runs its
    /// start-up on the next step.
    func continueQuestStart(
        _ quest: FormID, event: StoryEventData, hasTime: () -> Bool
    ) throws -> Bool {
        guard let runtime = questRuntime else { throw QuestError.unknownQuest(quest) }
        guard game.scripts.bridge != nil else {
            try startQuest(quest, event: event)
            return true
        }
        return try runtime.continueStart(quest, event: event, hasTime: hasTime)
    }

    func startQuest(_ quest: FormID, event: StoryEventData?) throws {
        guard let runtime = questRuntime else { throw QuestError.unknownQuest(quest) }
        if event != nil, game.scripts.bridge != nil {
            try runtime.prepareStart(quest, event: event)
            return
        }
        try runtime.startQuest(quest, event: event)
        if deferredStarts != nil {
            deferredStarts?.append(quest)
            return
        }
        game.scripts.bridge?.attachScripts(ofQuest: quest)
        finishStart(quest)
    }
}

/// The story events the world reports: a kill, and the player's change of location.
final class StoryLocationEvents {
    let game: any StoryWorldHost
    /// Nil until the first check; then the player's last known location, or none.
    private var lastPlayerLocation: ResolvedFormID??
    private var framesSinceLocationCheck = 0
    /// Murders between the kill step and the dead moment, with the rank before the death.
    private var waitingMurders: [ReferenceKey: Int8] = [:]
    /// Frames between location checks, because each builds a condition context.
    static let locationCheckInterval = 30

    init(game: any StoryWorldHost) {
        self.game = game
    }

    private var storyManager: any StoryManagerPort {
        game.storyManager
    }

    /// `KILL` is sent here, unless the kill is a murder: then it waits for the dead moment.
    func reportDying(victim: ReferenceKey, killer: ReferenceKey?, isSilent: Bool) {
        storyManager.social.noteKill(victim: victim, killer: killer)
        waitingMurders[victim] = nil
        guard !isSilent else { return }
        var rank: Int8 = 0
        if
            let killer, let known = game.scripts.bridge?.relationshipRank(
                of: victim,
                toward: killer
            )
        {
            rank = known ?? 0
        }
        // The second death of a raised actor is never a murder.
        let wasDead = game.scripts.bridge?.scriptedState(of: victim)
            .flag(ScriptedStateName.deathHandled) == true
        if wasDead || game.crime.killStatus(of: victim, by: killer) == .notMurder {
            sendKill(victim: victim, killer: killer, rank: rank)
        } else {
            waitingMurders[victim] = rank
        }
    }

    /// The murder is settled first, so the crime status can say whether it was reported.
    func reportDeath(victim: ReferenceKey, killer: ReferenceKey?) {
        game.crime.reportMurder(of: victim, by: killer)
        if let rank = waitingMurders.removeValue(forKey: victim) {
            sendKill(victim: victim, killer: killer, rank: rank)
        }
    }

    private func sendKill(victim: ReferenceKey, killer: ReferenceKey?, rank: Int8) {
        storyManager.send(.kill(
            (killer, victim),
            location: game.runtimeState.conditionContext().data.currentLocation(of: victim),
            status: game.crime.killStatus(of: victim, by: killer),
            rankBeforeDeath: rank
        ), answer: nil)
    }

    /// `CLOC` when the player's location changes: actor, old location, new location.
    func checkPlayerLocation() {
        framesSinceLocationCheck += 1
        guard framesSinceLocationCheck >= Self.locationCheckInterval else { return }
        framesSinceLocationCheck = 0
        let current = game.runtimeState.conditionContext().data.currentLocation(of: .player)
        defer { lastPlayerLocation = .some(current) }
        guard let previous = lastPlayerLocation, previous != current else { return }
        var event = StoryEventData(event: "CLOC")
        event.actor1 = .player
        event.location1 = previous
        event.location2 = current
        storyManager.send(event, answer: nil)
    }
}

/// The story parts over one host, and the world tick that drives scenes, talk, and events.
final class StoryFrameSteps {
    let hosts: any StoryWorldHosts
    let state: StoryPartState
    let now: () -> Date
    let events: StoryLocationEvents

    init(hosts: any StoryWorldHosts, state: StoryPartState, now: @escaping () -> Date) {
        self.hosts = hosts
        self.state = state
        self.now = now
        events = StoryLocationEvents(game: hosts)
    }

    var ambientTalk: StoryAmbientTalkAdapter {
        StoryAmbientTalkAdapter(
            game: hosts, state: state, sceneCast: sceneCast, sceneLines: sceneLines,
            acts: playerActs,
            witnesses: StoryCommentWitnessAdapter(game: hosts, sceneLines: sceneLines)
        )
    }

    var playerActs: StoryPlayerActsAdapter {
        StoryPlayerActsAdapter(game: hosts, state: state, sceneCast: sceneCast)
    }

    var scriptedSay: StoryScriptedSayAdapter {
        StoryScriptedSayAdapter(game: hosts, sceneLines: sceneLines)
    }

    var socialSearch: StorySocialSearchAdapter {
        StorySocialSearchAdapter(
            game: hosts, sceneCast: sceneCast, detection: StoryPlayerDetectionAdapter(game: hosts)
        )
    }

    var socialActs: StorySocialActsAdapter {
        StorySocialActsAdapter(game: hosts, ambientTalk: ambientTalk)
    }

    var sceneLines: StorySceneLinesAdapter {
        StorySceneLinesAdapter(game: hosts, state: state, now: now)
    }

    var sceneFacing: StorySceneFacingAdapter {
        StorySceneFacingAdapter(game: hosts)
    }

    var conversationPairs: StoryConversationPairAdapter {
        StoryConversationPairAdapter(game: hosts, state: state)
    }

    var sceneCast: StorySceneCastAdapter {
        StorySceneCastAdapter(game: hosts, state: state)
    }
}

extension StoryWorldAdapter {
    /// Reports kills and story events and reruns the session start.
    struct StoryEvents {
        let host: StoryWorldAdapter

        func reportDying(victim: ReferenceKey, killer: ReferenceKey?, isSilent: Bool) {
            let frames = host.frames
            frames.events.reportDying(victim: victim, killer: killer, isSilent: isSilent)
            if killer == .player {
                frames.ambientTalk.game.combat.loop?.noteKillingSeen(of: victim)
            }
        }

        func rerunSessionStart() {
            let game = host.game
            host.storyManager.social.reset()
            host.sceneCast.game.dialogue.endCommentWait()
            host.runSessionStart()
            game.packages.placeActorsAtPackagePlaces()
        }

        func reportStoryEvent(_ event: StoryEventData) {
            let game = host.game
            host.storyManager.sendLocated(event) { [game] in game.runtimeState.conditionContext() }
        }

        func conditionContext() -> ConditionContext {
            let game = host.game
            return game.dialogueWorld.conditionContext()
        }
    }
}
