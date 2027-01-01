public import OpenSkyActorsInterface
public import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMagicInterface
public import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyQuestsInterface
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkySaveInterface
public import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Witnesses that forward to the narrow parts of `MenuWorldAdapter`.
extension MenuWorldAdapter {
    public var menuInputConsumer: (any MenuInputConsumer)? {
        skillsRace.menuInputConsumer
    }

    public var renderer: (any RendererPort)? {
        skillsRace.renderer
    }

    public var gameFiles: (any GameFileSource)? {
        skillsRace.gameFiles
    }

    public var titleSettings: TitleMenuSettings {
        skillsRace.titleSettings
    }

    public var playerIdentity: PlayerIdentityState? {
        skillsRace.playerIdentity
    }

    public func startNewGame(at start: NewGameStart) {
        newGame.startNewGame(at: start)
    }

    public func startNewGame(_ request: AgentNewGameRequest) throws(AgentFailure) {
        try newGame.startNewGame(request)
    }

    public var lastNewGame: AgentNewGameRequest? {
        newGame.lastNewGame
    }

    public func holdWorldLoading() {
        newGame.holdWorldLoading()
    }

    public func quitApplication() {
        newGame.quitApplication()
    }

    public func setRaceMenuPrecached(_ isOn: Bool) {
        scriptMenus.setRaceMenuPrecached(isOn)
    }

    public func showRaceMenu(limited: Bool) {
        scriptMenus.showRaceMenu(limited: limited)
    }

    public func fastTravel(to marker: ReferenceKey) -> Bool {
        scriptMenus.fastTravel(to: marker)
    }

    public func setFastTravelEnabled(_ enabled: Bool) {
        scriptMenus.setFastTravelEnabled(enabled)
    }

    public func setHUDCartMode(_ enabled: Bool) {
        scriptMenus.setHUDCartMode(enabled)
    }

    public var isFastTravelEnabled: Bool {
        scriptMenus.isFastTravelEnabled
    }

    public func canFastTravel(to marker: ReferenceKey) -> Bool {
        scriptMenus.canFastTravel(to: marker)
    }

    public func addToMap(_ marker: ReferenceKey, allowFastTravel: Bool) {
        scriptMenus.addToMap(marker, allowFastTravel: allowFastTravel)
    }

    public func isMapMarkerVisible(_ marker: ReferenceKey) -> Bool {
        scriptMenus.isMapMarkerVisible(marker)
    }

    public func race(of actor: ReferenceKey) -> FormID? {
        scriptMenus.race(of: actor)
    }

    @discardableResult
    public func setRace(of actor: ReferenceKey, to race: FormID?) -> Bool {
        scriptMenus.setRace(of: actor, to: race)
    }

    public func sex(ofBase base: FormID) -> Int? {
        scriptMenus.sex(ofBase: base)
    }

    public func race(ofBase base: FormID) -> FormID? {
        scriptMenus.race(ofBase: base)
    }

    public func recordFlags(ofBase base: FormID) -> ActorBase.Flags? {
        scriptMenus.recordFlags(ofBase: base)
    }

    public func recordFlags(of actor: ReferenceKey) -> ActorBase.Flags? {
        scriptMenus.recordFlags(of: actor)
    }

    public func attacks(of actor: ReferenceKey) -> [RaceAttack] {
        scriptMenus.attacks(of: actor, race: race(of: actor))
    }

    public func leveledActorBase(of actor: ReferenceKey, base: FormID) -> LeveledActorBase? {
        scriptMenus.leveledActorBase(of: actor, base: base)
    }

    public func storedNPC(of actor: ReferenceKey, base: FormID) -> FormID? {
        scriptMenus.storedNPC(of: actor, base: base)
    }

    public func recordShouts(ofBase base: FormID) -> [ReferenceKey] {
        scriptMenus.recordShouts(ofBase: base)
    }

    public func shoutWordSlots() -> [ReferenceKey: [ReferenceKey?]] {
        scriptMenus.shoutWordSlots()
    }

    public func journalFavorites(_ stats: MiscStatsState) -> [String: String] {
        scriptMenus.journalFavorites(stats)
    }

    public func voiceType(ofBase base: FormID) -> FormID? {
        scriptMenus.voiceType(ofBase: base)
    }

    public func giftFilter(ofBase base: FormID) -> FormID? {
        scriptMenus.giftFilter(ofBase: base)
    }

    public func name(of form: FormID) -> String? {
        scriptMenus.name(of: form)
    }

    public func movePlayer(
        to target: ReferenceKey, offset: SIMD3<Float>, matchesRotation: Bool
    ) {
        scriptMenus.movePlayer(to: target, offset: offset, matchesRotation: matchesRotation)
    }

    public func openInventory(of actor: ReferenceKey) {
        scriptMenus.openInventory(of: actor)
    }

    public func showTrainingMenu(trainer: ReferenceKey) {
        scriptMenus.showTrainingMenu(trainer: trainer)
    }

    public func showGiftMenu(
        actor: ReferenceKey, giving: Bool, filter: [ReferenceKey?]?, showsStolenItems: Bool
    ) -> UInt64? {
        scriptMenus.showGiftMenu(
            actor: actor,
            giving: giving,
            filter: filter,
            showsStolenItems: showsStolenItems
        )
    }

    public func teleportPlayer(_ target: AgentTeleportTarget, openingRaceMenu: Bool) {
        teleports.teleportPlayer(target, openingRaceMenu: openingRaceMenu)
    }

    public func restorePlayerPlace(_ place: SavePlayerPlace) {
        teleports.restorePlayerPlace(place)
    }

    public func followView(_ target: AgentViewTarget) {
        teleports.followView(target)
    }
}
