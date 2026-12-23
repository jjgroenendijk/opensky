public import OpenSkyActorsInterface
import OpenSkyAgentControl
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
public import OpenSkyProgressionInterface
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkySaveInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `MenuWorldSkillsRaceAdapter` reads from the session.
@MainActor
public protocol MenuWorldSkillsRaceHost: MenuInputConsumer, SendableMetatype {
    var audio: any AudioPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
    var player: any PlayerPort { get }
    var playerBeastForm: PlayerBeastForm { get }
    var progression: any ProgressionPort { get }
    var renderer: (any RendererPort)? { get }
    var scripts: any ScriptPort { get }
    var swfMovies: any SWFMovieSourcePort { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var messages: any MessageCoordinatorPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `MenuWorldAdapter`, over its own narrow host.
public final class MenuWorldSkillsRaceAdapter: RaceMenuWorld, SkillsMenuWorld {
    public let game: any MenuWorldSkillsRaceHost
    let state: MenuPartState
    let gear: MenuWorldRaceGearAdapter

    init(game: any MenuWorldSkillsRaceHost, state: MenuPartState, gear: MenuWorldRaceGearAdapter) {
        self.game = game
        self.state = state
        self.gear = gear
    }
}

extension MenuWorldSkillsRaceAdapter {
    /// Nil until leveling is wired, so the menu does not open on an empty card.
    public var skillsMenuSource: (any SkillsMenuSource)? {
        game.progression.leveling == nil ? nil : game.progression
    }

    public var menuInputConsumer: (any MenuInputConsumer)? {
        game
    }

    public var isPlayerInBeastForm: Bool {
        game.playerBeastForm.isBeast
    }

    public func playLevelUpMusic() {
        game.audio.musicDirector?.playSpecialMusic(.levelUp)
    }

    public func askSkillsMenuQuestion(
        _ text: String, buttons: [String], answer: @escaping (Int) -> Void
    ) {
        game.messages.presentChoices(title: nil, text: text, buttons: buttons, answer: answer)
    }

    public var skillsMenuTexts: GameSettingTexts<SkillsMenuText> {
        game.mapWorld.settingTexts()
    }

    public var perkSkySource: PerkSkySource? {
        if state.perkSky == nil, let files = game.menuRecords?.scriptFileSystem {
            state.perkSky = PerkSkySource(fileSystem: files)
        }
        return state.perkSky
    }

    public var perkSkySettings: PerkSkySettings {
        let values = game.mapWorld.records?.statsSettings ?? [:]
        return PerkSkySettings { values[$0] }
    }

    public var renderer: (any RendererPort)? {
        game.renderer
    }

    var titleSettings: TitleMenuSettings {
        game.menuRecords.map {
            TitleMenuSettings.resolve(store: $0.gameSettings) { [game] in game.mapWorld.text($0) }
        } ?? .vanilla
    }

    var gameFiles: (any GameFileSource)? {
        game.swfMovies.fileSystem
    }

    public var viewCamera: FreeFlyCamera? {
        game.gameSession?.freeFlyCamera
    }

    public var uiScene: UIScene {
        get { game.gameSession?.uiScene ?? .empty }
        set { game.gameSession?.uiScene = newValue }
    }

    public var playerIdentity: PlayerIdentityState? {
        game.worldState.component(PlayerIdentityState.self, for: .player) ?? recordIdentity
    }

    public var playableRaces: [RaceChoice] {
        races.playableRaces
    }

    public var raceMenuLabels: RaceMenuLabels {
        races.raceMenuLabels
    }

    public var raceMenuDoneTexts: GameSettingTexts<RaceMenuDoneText> {
        game.mapWorld.settingTexts()
    }

    public func askRaceMenuQuestion(
        _ text: String, buttons: [String], answer: @escaping (Int) -> Void
    ) {
        game.messages.presentChoices(title: nil, text: text, buttons: buttons, answer: answer)
    }

    public func raceMenuOptions(race: FormID, isFemale: Bool) -> RaceMenuOptions {
        races.raceMenuOptions(race: race, isFemale: isFemale)
    }

    public func applyPlayerIdentity(_ identity: PlayerIdentityState) {
        if let old = playerIdentity?.race {
            game.magic.itemUse.changePlayerRace(from: old, to: identity.race)
        }
        game.worldState.set(identity, for: .player)
        game.player.refreshBody()
    }

    public func racePresets(race: FormID, isFemale: Bool) -> [RacePreset] {
        races.racePresets(race: race, isFemale: isFemale)
    }

    public func raceMenuClosed() {
        game.scripts.runtime?.queueRaceSwitchComplete(actor: .player)
    }

    public func playerGraphReal(named name: String) -> Float? {
        game.gameSession?.locomotion.realVariable(named: name)
    }

    public func setPlayerGraphReal(_ value: Float, named name: String) {
        game.gameSession?.locomotion.writeReal(value, to: name)
    }

    public func raisePlayerGraphEvent(_ name: String) {
        game.gameSession?.locomotion.raise(name)
    }

    public func setPlayerHeadLook(_ look: RaceMenuHeadLook?) {
        guard let session = game.gameSession else { return }
        session.locomotion.lookTargetOverride = look?.target(
            eye: session.playerEyePosition, facingYaw: session.locomotion.status.yaw
        )
    }
}

extension MenuWorldSkillsRaceAdapter {
    var races: RaceMenuReads {
        RaceMenuReads(game: game)
    }

    public var identityRecords: ActorIdentityRecords? {
        races.identityRecords
    }

    public var recordIdentity: PlayerIdentityState? {
        races.recordIdentity
    }

    var prisonerName: String {
        races.prisonerName
    }
}

/// The playable races, their head options, and the identities the race menu starts from.
struct RaceMenuReads {
    let game: any MenuWorldSkillsRaceHost

    var playableRaces: [RaceChoice] {
        (game.mapWorld.records?.playableRaces ?? []).map {
            RaceChoice(
                formID: $0.formID,
                name: game.mapWorld.text($0.name) ?? $0.editorID ?? "\($0.formID)",
                description: game.mapWorld.text($0.details.description, kind: .dlstrings) ?? ""
            )
        }
    }

    var raceMenuLabels: RaceMenuLabels {
        var texts: [String: String] = [:]
        for key in RaceMenuLabels.english.keys {
            texts[key] = game.mapWorld.text(game.mapWorld.records?.menuTexts[key])
        }
        return RaceMenuLabels(texts: texts, genders: game.mapWorld.settingTexts(GenderText.self))
    }

    func raceMenuOptions(race: FormID, isFemale: Bool) -> RaceMenuOptions {
        guard
            let records = game.mapWorld.records,
            let record = records.playableRaces.first(where: { $0.formID == race })
        else { return .empty }
        let chargen = records.chargen
        var options = RaceMenuOptions.build(
            head: isFemale ? record.details.headData.female : record.details.headData.male,
            parts: { chargen.parts($0, race: race, isFemale: isFemale).map(\.formID) },
            color: { chargen.colors[$0.rawValue]?.color },
            presets: racePresets(race: race, isFemale: isFemale)
        )
        options.partTypes = records
            .chargenTypes[ChargenTypeKey(race: race, isFemale: isFemale)] ?? [:]
        return options
    }

    func racePresets(race: FormID, isFemale: Bool) -> [RacePreset] {
        guard let record = game.mapWorld.records?.playableRaces.first(where: { $0.formID == race })
        else {
            return []
        }
        let head = isFemale ? record.details.headData.female : record.details.headData.male
        return Self.presetNPCs(
            race: race, isFemale: isFemale, listed: head.presets,
            actors: identityRecords?.templates.actors ?? [:]
        ).compactMap { preset in
            guard let npc = identityRecords?.templates.actors[preset.rawValue]
            else { return nil }
            let name = npc.editorID ?? "\(preset)"
            return RacePreset(
                name: name,
                face: PlayerIdentityState(record: npc, details: npc.details, name: name).face
            )
        }
    }

    /// Every `ACBS` `0x4` NPC of the race and sex but the player's base, in the race's
    /// `RPRM`/`RPRF` order first, then by form ID.
    static func presetNPCs(
        race: FormID, isFemale: Bool, listed: [FormID], actors: [UInt32: ActorBase]
    ) -> [FormID] {
        let flagged = actors.values.filter {
            $0.flags.contains(.chargenFacePreset) && $0.race == race
                && $0.isFemale == isFemale && $0.formID != MenuRecordData.playerBase
        }.map(\.formID)
        let order = Dictionary(listed.enumerated().map { ($1, $0) }) { first, _ in first }
        return flagged.sorted {
            (order[$0] ?? Int.max, $0.rawValue) < (order[$1] ?? Int.max, $1.rawValue)
        }
    }

    var identityRecords: ActorIdentityRecords? {
        game.menuRecords?.actorValueBaselines?.resolver
            .map(ActorIdentityRecords.init(resolver:))
    }

    /// The `Player` record's own identity, before the race menu changed it.
    var recordIdentity: PlayerIdentityState? {
        guard let player = game.mapWorld.records?.player else { return nil }
        return PlayerIdentityState(
            record: player, details: player.details,
            name: game.mapWorld.text(player.name) ?? prisonerName
        )
    }

    /// `sPrisoner`: the player's name until the race menu names them.
    var prisonerName: String {
        game.mapWorld.settingTexts(PlayerNameText.self)[.prisoner]
    }
}
