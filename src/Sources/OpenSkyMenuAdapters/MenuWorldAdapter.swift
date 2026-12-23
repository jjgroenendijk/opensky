// App side of the settings, the title menu, the race menu, and the menu
// natives. The rules live in the coordinators in OpenSkyMenus.

public import Foundation
import OpenSkyActorsInterface
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMagicInterface
public import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySaveInterface
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `MenuWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol MenuWorldHost: MenuInputConsumer, SendableMetatype {
    var mapWorld: any MapWorldPort { get }
}

/// Every host a `MenuWorldAdapter` part reads, all one object.
public typealias MenuWorldHosts = MenuWorldActorResetHost & MenuWorldHost & MenuWorldNewGameHost &
    MenuWorldRaceGearHost &
    MenuWorldScriptMenusHost & MenuWorldSettingsApplyHost & MenuWorldSkillsRaceHost &
    MenuWorldTeleportsHost

public final class MenuWorldAdapter {
    public let game: any MenuWorldHost
    public let state: MenuPartState
    lazy var titleBackdrop = MenuTitleBackdrop(game: hosts)

    let hosts: any MenuWorldHosts

    /// The world of the settings coordinator, which holds it weakly.
    public private(set) lazy var settingsApply = MenuWorldSettingsApplyAdapter(
        game: hosts, state: state
    )

    /// The world of the race and skills menus.
    public private(set) lazy var skillsRace = MenuWorldSkillsRaceAdapter(
        game: hosts, state: state, gear: raceGear
    )

    public var newGame: MenuWorldNewGameAdapter {
        MenuWorldNewGameAdapter(
            game: hosts, state: state, teleports: teleports, race: raceGear, actors: hosts
        )
    }

    private var raceGear: MenuWorldRaceGearAdapter {
        MenuWorldRaceGearAdapter(game: hosts)
    }

    public var scriptMenus: MenuWorldScriptMenusAdapter {
        MenuWorldScriptMenusAdapter(
            game: hosts, state: state, skillsRace: skillsRace, teleports: teleports
        )
    }

    public var teleports: MenuWorldTeleportsAdapter {
        MenuWorldTeleportsAdapter(
            game: hosts, state: state
        )
    }

    public init(
        game: some MenuWorldHosts,
        now: @escaping () -> Date
    ) {
        state = MenuPartState(now: now)
        hosts = game
        self.game = game
    }

    var records: MenuRecordData? {
        game.mapWorld.records
    }

    /// The name and race shown in the save list.
    public var playerNameAndRace: (name: String, race: String) {
        let identity = playerIdentity
        let race = records?.playableRaces.first { $0.formID == identity?.race }
        return (
            identity?.name ?? skillsRace.prisonerName,
            game.mapWorld.text(race?.name) ?? race?.editorID ?? ""
        )
    }

    public func shortName(ofBase base: FormID) -> String? {
        let actor = skillsRace.identityRecords?.templates.actors[base.rawValue]
        return game.mapWorld.text(actor?.details.shortName)
    }

    public func raceName(ofBase base: FormID) -> String? {
        guard let race = race(ofBase: base) else { return nil }
        let record = skillsRace.identityRecords?.races[race.rawValue]
        return game.mapWorld.text(record?.name) ?? record?.editorID
    }
}

extension MenuWorldAdapter: TitleMenuWorld {}

extension MenuWorldAdapter: PapyrusMenuBridge {}

extension MenuWorldAdapter {}

extension MenuWorldAdapter: MenuWorldPort {}
