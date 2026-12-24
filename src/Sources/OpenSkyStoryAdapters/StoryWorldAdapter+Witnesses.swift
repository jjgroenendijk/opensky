import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrime
public import OpenSkyDialogue
public import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuests
public import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// Witnesses that forward to the narrow parts of `StoryWorldAdapter`.
extension StoryWorldAdapter {
    public func notePlayerAct(_ act: PlayerAct, on object: ReferenceKey?) {
        frames.playerActs.notePlayerAct(act, on: object)
    }

    public func sayOwnLine(_ line: NPCSpeechLine, speaker: ReferenceKey) {
        ambientTalk.sayOwnLine(line, speaker: speaker)
    }

    @discardableResult
    public func sayTopic(
        _ subtype: FourCC,
        speaker: ReferenceKey,
        lookAt: ReferenceKey?
    ) -> Float? {
        ambientTalk.sayTopic(subtype, speaker: speaker, lookAt: lookAt)
    }

    public func requestConversation(speaker: ReferenceKey, partner: ReferenceKey) -> Bool {
        SceneAndDeathReads(host: self).requestConversation(speaker: speaker, partner: partner)
    }

    public func questAccess(
        store: WorldStateStore, quests: QuestStore, locations: LocationStore?
    ) -> any QuestAccess {
        QuestAccessBuilder.questAccess(of: self, store: store, quests: quests, locations: locations)
    }

    /// What a "stores text" alias stores for a reference.
    func aliasBaseObject(of key: ReferenceKey) -> FormID? {
        QuestAccessBuilder(owner: self).aliasBaseObject(of: key)
    }

    /// Whether a script marked the location cleared.
    static func isCleared(_ location: ResolvedFormID, in store: WorldStateStore) -> Bool {
        SceneAndDeathReads.isCleared(location, in: store)
    }

    /// Whether a destruction stage or a script marked the object destroyed.
    static func isDestroyed(_ key: ReferenceKey, in store: WorldStateStore) -> Bool {
        SceneAndDeathReads.isDestroyed(key, in: store)
    }

    /// Every actor the world state marks dead, in a loaded cell or not.
    static func savedDead(in store: WorldStateStore) -> Set<ReferenceKey> {
        SceneAndDeathReads.savedDead(in: store)
    }

    public func questReferenceSearch() -> QuestReferenceSearch? {
        socialSearch.questReferenceSearch()
    }

    /// "Create in" then moves the new item into the container or actor it stands at. A
    /// reference that no inventory takes stays placed there.
    public func createQuestReference(_ creation: QuestAliasCreation) -> ReferenceKey? {
        guard let key = socialSearch.createQuestReference(creation) else { return nil }
        if creation.isInsideAnchor {
            _ = game.inventory.scriptItems.scriptAdd(
                .reference(key), count: 1, to: creation.anchor
            )
        }
        return key
    }

    public func lineDuration(of info: TopicInfo, speaker: ReferenceKey) -> Float? {
        sceneLines.lineDuration(of: info, speaker: speaker)
    }

    public func isInVoiceRange(of info: TopicInfo, speaker: ReferenceKey) -> Bool {
        sceneLines.isInVoiceRange(of: info, speaker: speaker)
    }

    public func hasLoadedBody(_ actor: ReferenceKey) -> Bool {
        sceneLines.hasLoadedBody(actor)
    }

    public var conversationPairs: any SceneConversationPairs {
        frames.conversationPairs
    }

    public func sceneSpeakerFacesPlayer(_ speaker: ReferenceKey) -> Bool {
        sceneFacing.sceneSpeakerFacesPlayer(speaker)
    }

    public func currentPackage(of actor: ReferenceKey) -> FormID? {
        sceneCast.currentPackage(of: actor)
    }

    public func voicePaths(of info: FormID, speaker: ReferenceKey) -> [String] {
        sceneLines.voicePaths(of: info, speaker: speaker)
    }

    public func say(_ id: FormID, speaker: ReferenceKey) {
        sceneLines.say(id, speaker: speaker)
    }

    public func speak(
        info id: FormID,
        speaker: ReferenceKey,
        lookAt: ReferenceKey?,
        seconds: Float
    ) {
        sceneLines.speak(info: id, speaker: speaker, lookAt: lookAt, seconds: seconds)
    }

    public var sceneFragments: (any SceneFragmentDispatching)? {
        sceneCast.sceneFragments
    }

    public var sceneSeconds: Double {
        sceneCast.sceneSeconds
    }

    public func runScenePackages(
        _ packages: [FormID], actor: ReferenceKey, owner: ScenePackageOwner
    ) -> ScenePackageState {
        SceneAndDeathReads(host: self).runScenePackages(packages, actor: actor, owner: owner)
    }

    public func scenePackagesWereReplaced(
        actor: ReferenceKey, owner: ScenePackageOwner
    ) -> Bool {
        sceneCast.scenePackagesWereReplaced(actor: actor, owner: owner)
    }

    public func releaseScenePackages(actor: ReferenceKey, owner: ScenePackageOwner) {
        sceneCast.releaseScenePackages(actor: actor, owner: owner)
    }

    public func sceneActorStatus(_ actor: ReferenceKey) -> SceneActorStatus {
        var status = sceneCast.sceneActorStatus(actor)
        if !status.contains(.dead) {
            status.formUnion(frames.conversationPairs.fitness(of: actor))
        }
        if sceneLines.isFarFromPlayer(actor) {
            status.insert(.farFromPlayer)
        }
        if sceneLines.isChangingSeat(actor) {
            status.insert(.changingSeat)
        }
        return status
    }

    public func stopQuest(_ quest: FormID) {
        sceneCast.stopQuest(quest)
    }
}

extension StoryWorldAdapter {
    /// Requests conversations, reads destroyed and dead references, and runs scene packages.
    struct SceneAndDeathReads {
        let host: StoryWorldAdapter

        func requestConversation(speaker: ReferenceKey, partner: ReferenceKey) -> Bool {
            host.storyManager.social.requestConversation(
                speaker: speaker, partner: partner, now: host.sceneSeconds
            )
        }

        static func isCleared(_ location: ResolvedFormID, in store: WorldStateStore) -> Bool {
            store.component(ScriptedReferenceState.self, for: ReferenceKey(resolved: location))?
                .flag(ScriptedStateName.cleared) == true
        }

        static func isDestroyed(_ key: ReferenceKey, in store: WorldStateStore) -> Bool {
            store.component(ScriptedReferenceState.self, for: key)?
                .flag(ScriptedStateName.destroyed) == true
        }

        static func savedDead(in store: WorldStateStore) -> Set<ReferenceKey> {
            var dead: Set<ReferenceKey> = []
            for key in store.sortedDirtyKeys()
                where store.component(ActorDeathState.self, for: key)?.isDead == true
            {
                dead.insert(key)
            }
            return dead
        }

        /// The bases whose dead count is not 0. A `Reset` of a living unique actor makes it
        /// -1, which counts too (docs/skyrim/quests/alias-search.md).
        static func deadBases(
            in store: WorldStateStore, base: (ReferenceKey) -> ReferenceKey?
        ) -> Set<ReferenceKey> {
            var counts: [ReferenceKey: Int] = [:]
            for key in store.sortedDirtyKeys() {
                let isDead = store.component(ActorDeathState.self, for: key)?.isDead == true
                let change = store.component(ScriptedReferenceState.self, for: key)?
                    .value(ScriptedStateName.deadCountChange) ?? 0
                guard let base = store.placedTemporaryBase(of: key) ?? base(key) else { continue }
                counts[base, default: 0] += (isDead ? 1 : 0) + Int(change)
            }
            return Set(counts.filter { $0.value != 0 }.keys)
        }

        func runScenePackages(
            _ packages: [FormID], actor: ReferenceKey, owner: ScenePackageOwner
        ) -> ScenePackageState {
            host.sceneCast.runScenePackages(packages, actor: actor, owner: owner)
        }
    }
}

extension StoryWorldAdapter {
    /// Builds the quest runtime's access to the world, and the alias base reads it uses.
    struct QuestAccessBuilder {
        let owner: StoryWorldAdapter

        static func questAccess(
            of owner: StoryWorldAdapter,
            store: WorldStateStore, quests: QuestStore, locations: LocationStore?
        ) -> any QuestAccess {
            var runtime = QuestRuntime(store: store, quests: quests, locations: locations)
            let persistent = locations.map {
                owner.frames.state.persistentReferences
                    ?? RuntimeReferenceIndex(persistent: $0.persistentPlacements)
            }
            let worlds = locations.map(StoryWorldAdapter.persistentWorlds(of:)) ?? [:]
            let outside = locations.map(OutsideMemory.init(locations:))
            let searchedOutside = SearchedOutside()
            runtime.referenceSearch = { [weak owner] in
                var search = owner?.questReferenceSearch()
                search?.persistent = persistent
                if let locations, var limited = search {
                    SearchedCells.limit(
                        &limited, locations: locations,
                        residentWorldspace: owner?.socialSearch.game.streamer.residentWorldspace,
                        persistentWorlds: worlds
                    )
                    limited.searchedOutside = searchedOutside.keys(of: limited)
                    search = limited
                }
                search?.isDestroyed = { StoryWorldAdapter.isDestroyed($0, in: store) }
                search?.isLocationCleared = { [weak owner] location in
                    owner?.game.scripts.bridge?.isClearedThisHour(location)
                        ?? StoryWorldAdapter.isCleared(location, in: store)
                }
                search?.rolledObject = { owner?.firstRoll(of: $0) }
                if let outside {
                    search?.savedDead = StoryWorldAdapter.savedDead(in: store)
                    search?.deadBases = StoryWorldAdapter.SceneAndDeathReads
                        .deadBases(in: store) { outside.actorBases[$0] }
                    search?.listedActors = outside.listedActors
                    search?.listedActorBases = outside.actorBases
                    search?.locationOutside = outside.location(of:)
                }
                return search
            }
            runtime.referenceCreator = { [weak owner] creation in
                owner?.createQuestReference(creation)
            }
            runtime.aliasDataChanged = { [weak owner] changes in
                owner?.giveAliasData(changes)
            }
            runtime.aliasLocationObject = { [weak owner] location in
                owner?.game.scripts.bridge?.localFormID(of: ReferenceKey(resolved: location))
            }
            runtime.aliasBaseObject = { [weak owner] key in
                owner?.aliasBaseObject(of: key)
            }
            runtime.globalValue = { [weak owner] global in
                owner?.game.runtimeState.globalResolution().floatValue(for: global)
            }
            runtime.authoredGlobalValue = { [weak owner] global in
                GlobalResolution(defaults: owner?.game.runtimeState.globalStore)
                    .floatValue(for: global)
            }
            return runtime
        }

        /// The base of a reference, with a leveled actor resolved to the NPC that owns its name.
        func aliasBaseObject(of key: ReferenceKey) -> FormID? {
            guard key != .player else { return MenuRecordData.playerBase }
            let bridge = owner.game.scripts.bridge
            guard let base = bridge?.baseObject(of: key) else { return nil }
            guard let menus = bridge?.menus else { return base }
            return menus.storedNPC(of: key, base: base)
        }
    }
}
