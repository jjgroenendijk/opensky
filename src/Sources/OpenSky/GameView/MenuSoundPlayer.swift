// Plays an interface sound by the editor ID of its `SNDR` or `SOUN` record, such as
// `UIMenuOK`. The menu movies' `PlaySound` calls and lockpicking use it.

import Foundation
import OpenSkyAudio
import OpenSkyCells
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

    /// Plays at the camera. A missing record stays silent. The file loads off the
    /// main actor, so the first play of a sound may start late.
    func play(editorID: String) {
        guard
            let gameSession = dependencies.gameSession(),
            let engine = gameSession.worldAudio, engine.isRunning,
            let assets = dependencies.audio.assets,
            let resolved = dependencies.worldData()?.soundStore?.resolve(named: editorID),
            let path = engine.filePicker.path(for: resolved)
        else { return }
        let request = AudioPlayRequest(
            name: path,
            category: resolved.audioCategory ?? .effects,
            worldPosition: gameSession.freeFlyCamera.position,
            soundCategory: resolved.descriptor.category
        )
        assets.request(path) { result in
            _ = try? engine.playPositional(asset: result.get(), request: request)
        }
    }
}
