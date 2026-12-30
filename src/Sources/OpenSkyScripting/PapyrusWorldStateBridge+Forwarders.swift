// The bridge protocol requirements, each answered by the part that owns it.

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyConditions
public import OpenSkyCrimeInterface
public import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyQuestsInterface
public import OpenSkyScriptingInterface
import OpenSkyWorldInterface
public import OpenSkyWorldState

extension PapyrusWorldStateBridge {
    public var roles: PapyrusWorldRoles {
        PapyrusWorldRoles(
            quests: questScripts, actors: actorValues, magic: spellEffects,
            crime: crime, factions: factions, guards: guards
        )
    }

    /// Starts the quest as a script `Start()` does: aliases, scripts, then the start-up stage.
    /// - Returns: true when the quest runs afterwards.
    @discardableResult
    public func startQuest(for key: ReferenceKey) throws -> Bool {
        try questScripts.startQuest(for: key)
    }

    public func stopQuest(for key: ReferenceKey) throws {
        try questScripts.stopQuest(for: key)
    }

    public func dropQuest(for key: ReferenceKey) throws {
        try questScripts.dropQuest(for: key)
    }

    @discardableResult
    public func setQuestStage(_ stage: UInt16, for key: ReferenceKey) throws -> Bool {
        try questScripts.setQuestStage(stage, for: key)
    }

    @discardableResult
    public func startActorCombat(_ key: ReferenceKey, target: ReferenceKey) -> Bool {
        actorValues.startActorCombat(key, target: target)
    }

    @discardableResult
    public func stopActorCombat(_ key: ReferenceKey) -> Bool {
        actorValues.stopActorCombat(key)
    }

    public func stopActorCombatAlarm(_ key: ReferenceKey) {
        actorValues.stopActorCombatAlarm(key)
    }

    @discardableResult
    public func killActor(_ key: ReferenceKey, killer: ReferenceKey?) -> Bool {
        actorValues.killActor(key, killer: killer)
    }

    @discardableResult
    public func addSpell(_ spell: ReferenceKey, to actor: ReferenceKey) -> Bool {
        spellEffects.addSpell(spell, to: actor)
    }

    @discardableResult
    public func equipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool {
        spellEffects.equipSpell(spell, source: source, on: actor)
    }

    @discardableResult
    public func unequipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool {
        spellEffects.unequipSpell(spell, source: source, on: actor)
    }

    @discardableResult
    public func removeSpell(_ spell: ReferenceKey, from actor: ReferenceKey) -> Bool {
        spellEffects.removeSpell(spell, from: actor)
    }

    @discardableResult
    public func castSpell(
        _ spell: ReferenceKey, from source: ReferenceKey, at target: ReferenceKey?,
        blame: ReferenceKey?
    ) -> Bool {
        spellEffects.castSpell(spell, from: source, at: target, blame: blame)
    }

    public func isInFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool? {
        factions.isInFaction(actor, faction: faction)
    }

    public func factionRank(of actor: ReferenceKey, in faction: ReferenceKey) -> Int8?? {
        factions.factionRank(of: actor, in: faction)
    }

    @discardableResult
    public func addToFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool? {
        factions.addToFaction(actor, faction: faction)
    }

    @discardableResult
    public func removeFromFaction(_ actor: ReferenceKey, faction: ReferenceKey) -> Bool? {
        factions.removeFromFaction(actor, faction: faction)
    }

    public func relationshipRank(of actor: ReferenceKey, toward other: ReferenceKey) -> Int8?? {
        factions.relationshipRank(of: actor, toward: other)
    }

    public func isHostile(_ actor: ReferenceKey, toward other: ReferenceKey) -> Bool? {
        factions.isHostile(actor, toward: other)
    }

    public func formListEntries(of key: ReferenceKey) -> [ReferenceKey?]? {
        scriptState.formListEntries(of: key)
    }

    public func formHasKeyword(_ form: ReferenceKey, keyword: ReferenceKey) -> Bool? {
        formLists.formHasKeyword(form, keyword: keyword)
    }

    @discardableResult
    public func actorFlags(
        of key: ReferenceKey, record: ActorBase.Flags? = nil
    ) -> ActorBase.Flags? {
        actorValues.actorFlags(of: key, record: record)
    }

    public func placement(of key: ReferenceKey) -> ReferencePlacement? {
        referencePlacement.placement(of: key)
    }

    public func spawnReference(of base: ReferenceKey, at anchor: ReferenceKey) -> ReferenceKey? {
        referencePlacement.spawnReference(of: base, at: anchor)
    }

    public func spawnReference(
        of base: ReferenceKey, placement: PlacedReference.Placement
    ) -> ReferenceKey? {
        referencePlacement.spawnReference(of: base, placement: placement)
    }

    @discardableResult
    public func damageDestructible(_ key: ReferenceKey, amount: Float, forced: Bool) -> Bool {
        referenceEvents.damageDestructible(key, amount: amount, forced: forced)
    }

    public func destructionHealthLeft(of key: ReferenceKey) -> Float? {
        DestructionReads(host: self).destructionHealthLeft(of: key)
    }

    @discardableResult
    public func reachActorDestructionStages(
        _ key: ReferenceKey, health: Float, baseHealth: Float
    ) -> Bool {
        referenceEvents.reachActorStages(key, health: health, baseHealth: baseHealth)
    }

    public func takeDestructionChanges() -> [DestructionStageChange] {
        defer { runState.destructionChanges = [] }
        return runState.destructionChanges
    }

    public func takeDestructionOutlooks() -> [DestructionOutlook] {
        defer { runState.damagedObjects = [] }
        return runState.damagedObjects.sorted().map { referenceEvents.outlook(of: $0) }
    }

    public func relocate(_ key: ReferenceKey, to location: CellSceneLocation) {
        referencePlacement.relocate(key, to: location)
    }

    public func relocate(
        _ key: ReferenceKey, to location: CellSceneLocation, worldspace: String?
    ) {
        referencePlacement.relocate(key, to: location, worldspace: worldspace)
    }

    public func queueItemSold(base: ReferenceKey, by seller: ReferenceKey) {
        inventoryEvents.queueItemSold(base: base, by: seller)
    }

    public func queueItemRead(base: ReferenceKey) {
        inventoryEvents.queueItemRead(base: base)
    }

    public func queueItemEaten(_ item: FormID, by actor: ReferenceKey) {
        inventoryEvents.queueItemEaten(item, by: actor)
    }

    public func scriptedState(of key: ReferenceKey) -> ScriptedReferenceState {
        scriptState.scriptedState(of: key)
    }

    public func isOffStealthMeter(_ actor: ReferenceKey) -> Bool {
        scriptState.isOffStealthMeter(actor)
    }

    public func scriptedStateResolution() -> ScriptedStateConditionResolution {
        scriptState.scriptedStateResolution()
    }

    public func publishFactionReactions() {
        scriptState.publishFactionReactions()
    }

    public func updateScriptedState(
        of key: ReferenceKey, _ change: (inout ScriptedReferenceState) -> Void
    ) {
        scriptState.updateScriptedState(of: key, change)
    }

    public func setScriptedOwner(_ owner: ReferenceOwner, of key: ReferenceKey) {
        scriptState.updateScriptedState(of: key) { state in
            state.setFlag(Self.ownerSetName, true)
            switch owner {
            case let .actor(actor):
                state.setForm("actorOwner", actor)
                state.setForm("factionOwner", nil)
            case let .faction(faction, _):
                state.setForm("actorOwner", nil)
                state.setForm("factionOwner", faction)
            }
        }
    }

    public func publishLeveledEdits() {
        leveledEdits.publishLeveledEdits()
    }

    public func recordKill(victim: ReferenceKey, killer: ReferenceKey?) {
        recordReads.recordKill(victim: victim, killer: killer)
    }

    public func checkLocation(afterDeathOf victim: ReferenceKey) {
        recordReads.checkLocation(afterDeathOf: victim)
    }

    public func checkLocation(afterRevivalOf actor: ReferenceKey) {
        recordReads.checkLocation(afterRevivalOf: actor)
    }

    public func isClearedThisHour(_ location: ResolvedFormID) -> Bool {
        recordReads.isClearedThisHour(location)
    }

    public func recordHit(_ hit: ScriptHitEvent) {
        recordReads.recordHit(hit)
    }

    public var isPlayerSunGazing: Bool {
        sunGaze.isPlayerSunGazing
    }

    public var playerControlLocks: PlayerControlLocks {
        stateLinks.playerControlLocks
    }

    public func noteStolenValue(_ value: Int64, from faction: ReferenceKey, witnessed: Bool) {
        referenceRules.noteStolenValue(value, from: faction, witnessed: witnessed)
    }

    public func setPlayerEnemy(_ isEnemy: Bool, of faction: ReferenceKey) {
        referenceRules.setPlayerEnemy(isEnemy, of: faction)
    }

    @discardableResult
    public func attachRunningQuestScripts() -> Int {
        questScripts.attachRunningQuestScripts()
    }

    @discardableResult
    public func attachScripts(ofQuest id: FormID) -> Int {
        questScripts.attachScripts(ofQuest: id)
    }

    @discardableResult
    public func queuePackageEvent(slot: UInt32, package: FormID, actor: ReferenceKey) -> Int {
        storyEvents.queuePackageEvent(slot: slot, package: package, actor: actor)
    }

    @discardableResult
    public func queueStoryStartEvent(quest id: FormID, event: StoryEventData) -> Int {
        storyEvents.queueStoryStartEvent(quest: id, event: event)
    }

    @discardableResult
    public func resurrectActor(_ key: ReferenceKey) -> Bool {
        actorValues.resurrectActor(key)
    }

    @discardableResult
    public func runPackageFragment(of package: Package, slot: UInt32, actor: ReferenceKey) -> Bool {
        storyEvents.runPackageFragment(of: package, slot: slot, actor: actor)
    }

    public var perkFragments: any PapyrusPerkFragmentRunning {
        storyEvents
    }

    public var gameNatives: PapyrusGameNatives {
        get { natives.game }
        set { natives.game = newValue }
    }

    public var menus: (any PapyrusMenuBridge)? {
        ports.menus
    }

    public func referenceState(for key: ReferenceKey) -> ReferenceState? {
        referenceReads.referenceState(for: key)
    }

    public func linkedReferences(of key: ReferenceKey) -> [LinkedReference] {
        referenceReads.linkedReferences(of: key)
    }

    public func baseObject(of key: ReferenceKey) -> FormID? {
        referenceReads.baseObject(of: key)
    }

    /// Turns a resident reference as `SetAngle` does, and answers the angles written.
    @discardableResult
    public func setAngle(_ key: ReferenceKey, to rotation: SIMD3<Float>) -> SIMD3<Float>? {
        guard let state = referenceState(for: key) else { return nil }
        let written = scriptMovedTransform(
            key,
            to: PlacedReference.Placement(position: state.transform.position, rotation: rotation),
            previous: state.transform
        )
        write(written.erased, for: key)
        return written.rotation
    }

    public func scriptMoveTilt(
        of key: ReferenceKey, at position: SIMD3<Float>, heading: Float
    ) -> SIMD2<Float> {
        natives.actor.navmeshTilt?(key, position, heading) ?? .zero
    }

    public func isNonPlayerActor(_ key: ReferenceKey) -> Bool {
        key != playerKey && actorValues.actorHolder(for: key) != nil
    }

    @discardableResult
    public func write(_ component: WorldStateComponentValue, for key: ReferenceKey) -> Bool {
        activations.write(component, for: key)
    }

    @discardableResult
    public func activate(
        _ target: ReferenceKey, by activator: ReferenceKey, togglesOpen: Bool
    ) -> PapyrusActivationOutcome {
        activations.activate(target, by: activator, togglesOpen: togglesOpen)
    }

    public func globalValue(for key: ReferenceKey) -> GlobalValue? {
        globalReads.globalValue(for: key)
    }

    @discardableResult
    public func setGlobal(_ raw: Float, for key: ReferenceKey) -> Bool {
        globalReads.setGlobal(raw, for: key)
    }

    public func scriptActivate(_ target: ReferenceKey, by activator: ReferenceKey) -> Bool {
        activations.scriptActivate(target, by: activator, defaultProcessingOnly: false)
    }

    /// The actor an `AttachAshPile` pile stands for; nil for anything else.
    public func ashPileOwner(of key: ReferenceKey) -> ReferenceKey? {
        activations.ashPileOwner(of: key)
    }

    public func localFormID(of key: ReferenceKey) -> FormID? {
        referenceReads.localFormID(of: key)
    }

    public func referenceKey(forFormID formID: FormID) -> ReferenceKey? {
        referenceReads.referenceKey(forFormID: formID)
    }

    public func placedReference(for key: ReferenceKey) -> PlacedReference? {
        referenceReads.placedReference(for: key)
    }

    public func lockState(for key: ReferenceKey) -> ReferenceLockState? {
        referenceReads.lockState(for: key)
    }

    /// The actor `KillSilent` is killing, so the host skips the story-manager `KILL` event.
    public var silentDeath: ReferenceKey? {
        runState.silentDeath
    }

    public var dialogueFragments: any DialogueFragmentDispatching {
        fragments
    }

    public var sceneFragments: any SceneFragmentDispatching {
        fragments
    }
}

extension PapyrusWorldStateBridge {
    /// Reads the destruction health left.
    struct DestructionReads {
        let host: PapyrusWorldStateBridge

        func destructionHealthLeft(of key: ReferenceKey) -> Float? {
            host.referenceEvents.destructibleData(of: key).map {
                Float($0.health) - host.referenceEvents.destruction(of: key).damage
            }
        }
    }
}
