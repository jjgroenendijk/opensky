// Plays an interface sound by the editor ID of its `SNDR` or `SOUN` record, such as
// `UIMenuOK`, or adds the music type of that name. The menu movies' `PlaySound` calls and
// lockpicking use it. See docs/skyrim/formats/sound.md#soun.

import Foundation
import OpenSkyAudio
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld

/// What `MenuSoundPlayer` reads from the session. `GameViewController` conforms.
@MainActor
protocol MenuSoundHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var worldData: WorldDataStores? { get }
}

/// What a menu sound needs. Closures, because a reload replaces the session and
/// the data.
struct MenuSoundDependencies {
    let audio: any AudioPort
    let gameSession: () -> (any GameSessionPort)?
    let worldData: () -> WorldDataStores?
}

extension MenuSoundDependencies {
    init(game: any MenuSoundHost) {
        self.init(
            audio: game.audio,
            gameSession: { [unowned game] in game.gameSession },
            worldData: { [unowned game] in game.worldData }
        )
    }
}

final class MenuSoundPlayer {
    /// The movies' `PlayOKSound` call plays this descriptor.
    static let okSound = "UIMenuOK"

    private let dependencies: MenuSoundDependencies

    init(_ dependencies: MenuSoundDependencies) {
        self.dependencies = dependencies
    }

    /// Plays flat, with no place, as every interface sound does. A name that is no sound
    /// adds the music type of that name; a name that is neither stays silent. The file
    /// loads off the main actor, so the first play of a sound may start late.
    func play(editorID: String) {
        guard
            let gameSession = dependencies.gameSession(),
            let engine = gameSession.worldAudio, engine.isRunning,
            let assets = dependencies.audio.assets
        else { return }
        guard let resolved = dependencies.worldData()?.soundStore?.resolve(named: editorID) else {
            dependencies.audio.musicDirector?.addInterfaceMusic(named: editorID)
            return
        }
        guard let play = engine.nextPlay(of: resolved) else { return }
        var request = AudioPlayRequest(
            name: play.path,
            category: resolved.audioCategory ?? .effects,
            worldPosition: gameSession.freeFlyCamera.position,
            soundCategory: resolved.descriptor.category
        )
        request.apply(play)
        assets.request(play.path, rank: play.loadRank) { [request] result in
            attempt { try engine.playNonPositional(asset: result.get(), request: request) }
        }
    }
}
