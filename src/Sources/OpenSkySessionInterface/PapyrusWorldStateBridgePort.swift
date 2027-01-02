public import OpenSkyCombatInterface
public import OpenSkyConditions
public import OpenSkyCrimeInterface
public import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkyQuestsInterface
public import OpenSkyScriptingInterface
public import OpenSkyWorldState

/// What the world adapters use of `PapyrusWorldStateBridge`.
public protocol PapyrusWorldStateBridgePort: AnyObject {
    var dialogueFragments: any DialogueFragmentDispatching { get }
    var sceneFragments: any SceneFragmentDispatching { get }
    @discardableResult func activate(
        _ target: ReferenceKey,
        by activator: ReferenceKey,
        togglesOpen: Bool
    ) -> PapyrusActivationOutcome
    /// `ObjectReference.Activate`. False when the use is refused or blocked.
    func scriptActivate(_ target: ReferenceKey, by activator: ReferenceKey) -> Bool
    func actorFlags(of key: ReferenceKey, record: ActorBase.Flags?) -> ActorBase.Flags?
    /// Whether the base an actor uses now is Unique; nil when no record of it is known.
    func isUnique(_ key: ReferenceKey) -> Bool?
    @discardableResult func addSpell(_ spell: ReferenceKey, to actor: ReferenceKey) -> Bool
    @discardableResult func equipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool
    @discardableResult func unequipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool
    @discardableResult func attachRunningQuestScripts() -> Int
    @discardableResult func attachScripts(ofQuest id: FormID) -> Int
    func baseObject(of key: ReferenceKey) -> FormID?
    @discardableResult func castSpell(
        _ spell: ReferenceKey,
        from source: ReferenceKey,
        at target: ReferenceKey?,
        blame: ReferenceKey?
    ) -> Bool
    func formHasKeyword(_ form: ReferenceKey, keyword: ReferenceKey) -> Bool?
    var formIDResolver: FormIDResolver? { get }
    var gameNatives: PapyrusGameNatives { get set }
    func isHostile(_ actor: ReferenceKey, toward other: ReferenceKey) -> Bool?
    func isInFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool?
    /// The actor's rank in the faction: nil when it is not a member, nil nil without data.
    func factionRank(of actor: ReferenceKey, in faction: ReferenceKey) -> Int8??
    @discardableResult func addToFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool?
    @discardableResult func removeFromFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool?
    var isPlayerSunGazing: Bool { get }
    @discardableResult func killActor(
        _ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Bool
    func actorCause(of key: ReferenceKey) -> ReferenceKey?
    /// Stores the actor to blame for what `key` does; nil clears it.
    func setActorCause(_ actor: ReferenceKey?, on key: ReferenceKey)
    func localFormID(of key: ReferenceKey) -> FormID?
    func lockState(for key: ReferenceKey) -> ReferenceLockState?
    func checkLocation(afterDeathOf victim: ReferenceKey)
    /// Runs the location's boss check when none ran for a fill in this game hour.
    func isClearedThisHour(_ location: ResolvedFormID) -> Bool
    func restoreTranslations(_ saved: [ReferenceKey: SavedTranslation])
    /// Turns a resident reference as `SetAngle` does, and answers the angles written.
    @discardableResult func setAngle(
        _ key: ReferenceKey,
        to rotation: SIMD3<Float>
    ) -> SIMD3<Float>?
    @discardableResult func translate(
        _ key: ReferenceKey,
        to position: SIMD3<Float>,
        speed: Float
    ) -> Bool
    func savedTranslations() -> [ReferenceKey: SavedTranslation]
    var menus: (any PapyrusMenuBridge)? { get }
    func setPlayerEnemy(_ isEnemy: Bool, of faction: ReferenceKey)
    func noteStolenValue(_ value: Int64, from faction: ReferenceKey, witnessed: Bool)
    func placement(of key: ReferenceKey) -> ReferencePlacement?
    var playerControlLocks: PlayerControlLocks { get }
    func publishFactionReactions()
    func publishLeveledEdits()
    var questRuntime: (any QuestAccess)? { get }
    /// Sends `OnRead` to the scripts on base item `base`.
    func queueItemRead(base: ReferenceKey)
    /// Sends `OnSell` to the scripts on base item `base`, which `seller` sold.
    func queueItemSold(base: ReferenceKey, by seller: ReferenceKey)
    /// Sends `OnObjectEquipped` for an item that is used up, so the inventory never shows it.
    func queueItemEaten(_ item: FormID, by actor: ReferenceKey)
    @discardableResult func queuePackageEvent(
        slot: UInt32,
        package: FormID,
        actor: ReferenceKey
    ) -> Int
    @discardableResult func queueStoryStartEvent(quest id: FormID, event: StoryEventData) -> Int
    func recordHit(_ hit: ScriptHitEvent)
    func recordKill(victim: ReferenceKey, killer: ReferenceKey?)
    func referenceKey(forFormID formID: FormID) -> ReferenceKey?
    func referenceState(for key: ReferenceKey) -> ReferenceState?
    func relationshipRank(of actor: ReferenceKey, toward other: ReferenceKey) -> Int8??
    func relocate(_ key: ReferenceKey, to location: CellSceneLocation)
    /// `worldspace` is the editor ID of an exterior `location`'s worldspace; nil for an interior.
    func relocate(_ key: ReferenceKey, to location: CellSceneLocation, worldspace: String?)
    @discardableResult func removeSpell(_ spell: ReferenceKey, from actor: ReferenceKey) -> Bool
    @discardableResult func resurrectActor(_ key: ReferenceKey) -> Bool
    @discardableResult func runPackageFragment(
        of package: Package,
        slot: UInt32,
        actor: ReferenceKey
    ) -> Bool
    var perkFragments: any PapyrusPerkFragmentRunning { get }
    /// The End script of a spoken line, of any actor, is queued or not over yet.
    var isLineEndRunning: Bool { get }
    func scriptedState(of key: ReferenceKey) -> ScriptedReferenceState
    /// Whether the test for the player's highest detection leaves `actor` out.
    func isOffStealthMeter(_ actor: ReferenceKey) -> Bool
    func scriptedStateResolution() -> ScriptedStateConditionResolution
    @discardableResult func setQuestStage(_ stage: UInt16, for key: ReferenceKey) throws -> Bool
    /// Puts the progress of each `Reset` that waits for a fade in the world state.
    func storeWaitingResets()
    /// Drops the fades of the session and goes on with those the world state holds.
    func resumeWaitingResets()
    /// Brings a dead actor outside the loaded area back to life where its body lies.
    func respawnActor(_ key: ReferenceKey)
    /// Fades a loaded actor out, runs `finish`, and fades it in again. False for an actor
    /// that is not loaded.
    func fadeBodyOut(
        _ key: ReferenceKey, seconds: Float, finish: @escaping () -> Void
    ) -> Bool
    /// Drops the `finish` of an actor that fades out, and fades it in again.
    func fadeBodyBackIn(_ key: ReferenceKey)
    func spawnReference(of base: ReferenceKey, at anchor: ReferenceKey) -> ReferenceKey?
    /// A new reference of `base` at `placement`, in the cell the player stands in.
    func spawnReference(of base: ReferenceKey, placement: PlacedReference.Placement)
        -> ReferenceKey?
    /// Damages a destructible reference through its stages; forced damage passes the
    /// Ignore External Damage flag. False when it has no `DEST` data.
    @discardableResult func damageDestructible(
        _ key: ReferenceKey, amount: Float, forced: Bool
    ) -> Bool
    /// Health left on a destructible reference; nil when it has no `DEST` data.
    func destructionHealthLeft(of key: ReferenceKey) -> Float?
    /// The destruction stages passed since the last call, oldest first.
    func takeDestructionChanges() -> [DestructionStageChange]
    /// What lies ahead of each object that took damage since the last call.
    func takeDestructionOutlooks() -> [DestructionOutlook]
    /// Moves an actor's `DEST` stages after a hit; true when it passed one.
    @discardableResult
    func reachActorDestructionStages(_ key: ReferenceKey, health: Float, baseHealth: Float)
        -> Bool
    @discardableResult func startActorCombat(_ key: ReferenceKey, target: ReferenceKey) -> Bool
    @discardableResult func stopActorCombat(_ key: ReferenceKey) -> Bool
    func stopQuest(for key: ReferenceKey) throws
    /// Ends the quest now, without its shut-down stages.
    func dropQuest(for key: ReferenceKey) throws
    func updateScriptedState(of key: ReferenceKey, _ change: (inout ScriptedReferenceState) -> Void)
    /// Sets `key`'s owner as `SetActorOwner` or `SetFactionOwner` would.
    func setScriptedOwner(_ owner: ReferenceOwner, of key: ReferenceKey)
    @discardableResult func write(_ component: WorldStateComponentValue, for key: ReferenceKey)
        -> Bool
}

/// The default arguments a protocol requirement cannot carry.
extension PapyrusWorldStateBridgePort {
    @discardableResult public func actorFlags(of key: ReferenceKey) -> ActorBase.Flags? {
        actorFlags(of: key, record: nil)
    }
}

extension PapyrusWorldStateBridgePort {
    public func questKey(editorID: String) -> ReferenceKey? {
        questRuntime?.quests.key(editorID: editorID)
    }
}

extension PapyrusWorldStateBridgePort {
    /// Kills `key` in the usual way.
    @discardableResult
    public func killActor(_ key: ReferenceKey, killer: ReferenceKey?) -> Bool {
        killActor(key, killer: killer, manner: [])
    }
}
