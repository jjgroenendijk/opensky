import OpenSkyActorsInterface
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMagicInterface
public import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkySaveInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `MenuWorldSettingsApplyAdapter` reads from the session.
@MainActor
public protocol MenuWorldSettingsApplyHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var cameraInput: any CameraInputStatePort { get }
    var combat: any CombatPort { get }
    var hud: any HUDPort { get }
    var renderer: (any RendererPort)? { get }
    var subtitles: any SubtitlePort { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var localizedStringsLoader: (() -> LocalizedStrings)? { get }
}

/// Part of `MenuWorldAdapter`, over its own narrow host.
public final class MenuWorldSettingsApplyAdapter: PlayerSettingsWorld {
    public let game: any MenuWorldSettingsApplyHost
    public let state: MenuPartState

    init(game: any MenuWorldSettingsApplyHost, state: MenuPartState) {
        self.game = game
        self.state = state
    }
}

extension MenuWorldSettingsApplyAdapter {
    public func applyAudioEnabled(_ enabled: Bool) {
        game.audio.audioEnabled = enabled
    }

    public func applyMasterVolume(_ volume: Float) {
        game.audio.audioMasterVolume = volume
    }

    public var audioMenuCategories: [AudioMenuCategory] {
        guard let store = game.menuRecords?.soundStore else { return [] }
        let strings = game.localizedStringsLoader?()
        return store.audioMenuCategories { strings?.resolve($0) }
    }

    public func applyCategoryVolume(_ volume: Float, soundCategoryKey: String) {
        game.audio.setCategoryMenuValue(volume, categoryKey: soundCategoryKey)
    }

    public func applyLook(sensitivity: Float, inverted: Bool) {
        game.cameraInput.lookScale = sensitivity
        game.cameraInput.invertLook = inverted
    }

    public func applyHUD(_ hud: PlayerHUDSettings) {
        game.hud.update {
            $0.crosshairEnabled = hud.crosshair
            $0.compassEnabled = hud.compass
            $0.floatingMarkersEnabled = hud.floatingMarkers
        }
        game.renderer?.swfOpacity = hud.opacity
        game.subtitles.apply(hud.subtitles)
    }

    public func applyDifficulty(index: Int) {
        game.combat.difficulty = DifficultyLevel(index: index)
    }

    public func applyBindings(_ bindings: InputBindings) {
        state.applyViewBindings(bindings)
    }
}
