public import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyQuestsInterface
public import OpenSkyScriptingInterface
public import OpenSkyWorldState

/// What the world adapters use of `StoryWorldAdapter`.
public protocol StoryWorldPort: AnyObject, PapyrusStoryBridge {
    /// The player did something that an NPC near him may comment on.
    func notePlayerAct(_ act: PlayerAct, on object: ReferenceKey?)
    func lineDuration(of info: TopicInfo, speaker: ReferenceKey) -> Float?
    /// The quest runtime the Papyrus `Quest` natives read and write, over `store`.
    func questAccess(
        store: WorldStateStore, quests: QuestStore, locations: LocationStore?
    ) -> any QuestAccess
    /// The kill step of a death. A silent one sends no kill event.
    func reportDying(victim: ReferenceKey, killer: ReferenceKey?, isSilent: Bool)
    /// The dead moment: the murder, and the kill event that waited for it.
    func reportDeath(victim: ReferenceKey, killer: ReferenceKey?)
    func rerunSessionStart()
    /// The start-game pass over the restored state: it starts the quests a save lacks.
    func runSessionStart()
    /// A `DialogueActivate` package's conversation with an NPC. False when either is busy.
    func requestConversation(speaker: ReferenceKey, partner: ReferenceKey) -> Bool
    func say(_ id: FormID, speaker: ReferenceKey)
    func sayOwnLine(_ line: NPCSpeechLine, speaker: ReferenceKey)
    @discardableResult func sayTopic(
        _ subtype: FourCC,
        speaker: ReferenceKey,
        lookAt: ReferenceKey?
    ) -> Float?
    var sceneSeconds: Double { get }
    var scenes: any ScenePort { get }
    func speak(info id: FormID, speaker: ReferenceKey, lookAt: ReferenceKey?, seconds: Float)
    @discardableResult func startOpeningQuest() -> Bool
    /// Leaves the world as it is after the opening, without playing it. False when
    /// a quest is missing or a stage did not run.
    @discardableResult func skipOpeningQuest(side: OpeningSkip.Side) -> Bool
    func voicePaths(of info: FormID, speaker: ReferenceKey) -> [String]
}
