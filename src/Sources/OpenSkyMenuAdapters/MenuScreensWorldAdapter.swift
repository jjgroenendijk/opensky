// App side of the smaller menu screens: wait and rest, training, books, help, magic,
// gifts, crafting, and text entry. Each coordinator holds its rules; this adapter
// only reads and writes the session for them.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCells
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `MenuScreensWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol MenuScreensWorldHost: MenuInputConsumer, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hud: any HUDPort { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
    var runtimeState: any RuntimeStatePort { get }
    var renderer: (any RendererPort)? { get }
    var saveGames: any SaveGameWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// What resting needs beside the clock: the use of the bed, the journal's rest stats, and
/// the actors' places.
@MainActor
public protocol MenuScreensRestHost: AnyObject, SendableMetatype {
    var furniture: any FurniturePort { get }
    var packages: any PackagePort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Every host a `MenuScreensWorldAdapter` part reads, all one object.
public typealias MenuScreensWorldHosts = ItemMenuBarHost & MenuScreensCraftingDeskHost &
    MenuScreensGiftListsHost &
    MenuScreensGuidesHost & MenuScreensRestHost & MenuScreensWorldHost

public final class MenuScreensWorldAdapter {
    public let game: any MenuScreensWorldHost

    let hosts: any MenuScreensWorldHosts

    public var craftingDesk: MenuScreensCraftingDeskAdapter {
        MenuScreensCraftingDeskAdapter(
            game: hosts
        )
    }

    var enchanterDesk: MenuScreensEnchanterAdapter {
        MenuScreensEnchanterAdapter(game: hosts)
    }

    public var enchanter: any CraftingMenuEnchanter {
        enchanterDesk
    }

    public var guides: MenuScreensGuidesAdapter {
        MenuScreensGuidesAdapter(game: hosts)
    }

    public var giftLists: MenuScreensGiftListsAdapter {
        MenuScreensGiftListsAdapter(
            game: hosts
        )
    }

    public var itemMenuBar: ItemMenuBar {
        ItemMenuBarReader(game: hosts).bar
    }

    public init(game: some MenuScreensWorldHosts) {
        hosts = game
        self.game = game
    }

    public var renderer: (any RendererPort)? {
        game.renderer
    }

    public var viewCamera: FreeFlyCamera? {
        game.gameSession?.freeFlyCamera
    }

    public var uiScene: UIScene {
        get { game.gameSession?.uiScene ?? .empty }
        set { game.gameSession?.uiScene = newValue }
    }

    public var menuInputConsumer: (any MenuInputConsumer)? {
        game
    }

    public func showHUDNotification(_ text: String) {
        game.hud.showNotification(text)
    }
}

extension MenuScreensWorldAdapter: TweenMenuWorld {
    public var tweenLevel: TweenMenuLevel {
        RestAndLevel(owner: self).tweenLevel
    }

    public func setMenuViewOffset(_ offset: MenuViewOffset) {
        game.gameSession?.menuViewOffset = offset
    }
}

/// The journal's bottom bar reads the same date and level as the Tween menu.
extension MenuScreensWorldAdapter: JournalBottomBarSource {}

extension MenuScreensWorldAdapter: SleepWaitWorld {
    public var gameDateText: String? {
        game.gameSession.map { game.runtimeState.dateLine(of: $0.gameClock) }
    }

    public func restRefusal(sleeping: Bool, bed: FormID?) -> String? {
        rest.restRefusal(sleeping: sleeping, bed: bed)
    }

    public func beginRest(hours: Int, sleeping: Bool) {
        if sleeping {
            game.gameSession?.fadeToBlack(hold: 0, length: FadeOverlayTimes.sleep, then: nil)
        }
        RestAndLevel(owner: self).begin(hours: hours, sleeping: sleeping)
    }

    public func passRestStep() {
        RestAndLevel(owner: self).passStep()
    }

    public func endRest(hoursPassed: Int, sleeping: Bool, interrupted: Bool) {
        RestAndLevel(owner: self).end(
            hoursPassed: hoursPassed, sleeping: sleeping, interrupted: interrupted
        )
        if sleeping {
            game.gameSession?.fadeFromBlack(hold: 0, length: FadeOverlayTimes.sleep)
        }
    }

    /// Passes the hours at once, without the menu and its fade, for the agent.
    public func passTime(hours: Int, sleeping: Bool) {
        let rest = RestAndLevel(owner: self)
        rest.begin(hours: hours, sleeping: sleeping)
        for _ in 0 ..< max(0, hours) * RestTimeSteps.perHour {
            rest.passStep()
        }
        rest.end(hoursPassed: hours, sleeping: sleeping, interrupted: false)
    }
}

extension MenuScreensWorldAdapter: MenuScreensWorldPort {}

extension MenuScreensWorldAdapter {
    /// Passes time for waiting and sleeping and reads the level shown in the tween menu.
    struct RestAndLevel {
        let owner: MenuScreensWorldAdapter

        var tweenLevel: TweenMenuLevel {
            let hosts = owner.hosts
            let progression = hosts.progression
            let player = progression.skillsMenuPlayer
            let leveling = progression.leveling
            return TweenMenuLevel(
                level: player.level, progress: player.levelProgress,
                levelsReady: leveling?.levelsReady ?? 0,
                pendingAttributePicks: leveling?.state.pendingAttributePicks ?? 0
            )
        }

        func begin(hours: Int, sleeping: Bool) {
            let game = owner.game
            guard let gameSession = game.gameSession else { return }
            game.saveGames.autosave(sleeping ? .rest : .wait)
            owner.hosts.packages.beginRest()
            guard sleeping else { return }
            let start = gameSession.gameClock
            let end = GameClock(
                totalGameSeconds: start.totalGameSeconds + Double(hours) * GameClock.secondsPerHour
            )
            game.scripts.reportSleepStart(
                start: Double(start.daysPassed), end: Double(end.daysPassed)
            )
        }

        /// The clock, the other actors, the weather, then the player's effects and regeneration.
        func passStep() {
            let game = owner.game
            guard let gameSession = game.gameSession else { return }
            let step = RestTimeSteps.stepSeconds
            gameSession.gameTime.passTime(to: GameClock(
                totalGameSeconds: gameSession.gameClock.totalGameSeconds + step
            ))
            owner.hosts.packages.passRestStep(gameSeconds: step)
            gameSession.updateWeather(deltaTime: 0)
            // Effect durations are real seconds: game seconds over the timescale.
            let timescale = Double(max(gameSession.currentTimescale, 1))
            game.magic.frameStep.elapseRestTime(seconds: step / timescale)
        }

        /// Game-time updates wait for the last step, so each due one fires once.
        func end(hoursPassed: Int, sleeping: Bool, interrupted: Bool) {
            let game = owner.game
            let hosts = owner.hosts
            guard game.gameSession != nil else { return }
            hosts.worldState.incrementMiscStat(
                sleeping ? "Hours Slept" : "Hours Waiting", by: Int32(hoursPassed)
            )
            if sleeping {
                if let values = game.actorValues.runtime {
                    let health = values.maximums(of: .player).health
                    values.restore(.health, by: health, on: .player)
                }
                game.scripts.reportSleepStop(interrupted: interrupted)
            }
            game.scripts.advanceRestStep()
            hosts.packages.endRest()
        }
    }
}
