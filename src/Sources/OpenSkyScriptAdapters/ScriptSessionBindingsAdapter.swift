public import Foundation
import OpenSkyActorPresentation
import OpenSkyAgentControl
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyRuntimeState
import OpenSkyScripting
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `ScriptSessionBindingsAdapter` reads from the session.
@MainActor
public protocol ScriptSessionBindingsHost: AnyObject, SendableMetatype {
    var effects: any EffectsPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var drawableSize: CGSize { get }
    var menuWorld: any MenuWorldPort { get }
    var movieWorld: any MovieWorldPort { get }
    func quitApplication()
    func quitToMainMenu()
    var renderer: (any RendererPort)? { get }
    var saveGames: any SaveGameWorldPort { get }
    var titleSequence: any TitleSequencePort { get }
}

/// Part of `ScriptWorldAdapter`, over its own narrow host.
public struct ScriptSessionBindingsAdapter {
    public let game: any ScriptSessionBindingsHost
    public let state: ScriptPartState
    public let playerBindings: ScriptPlayerBindingsAdapter
    public let referenceBindings: ScriptReferenceBindingsAdapter
    public let soundBindings: ScriptSoundBindingsAdapter
    public let nodeBindings: ScriptNodeBindingsAdapter
}

extension ScriptSessionBindingsAdapter {
    /// The game writes into its install folder, which OpenSky keeps read-only, so the
    /// capture goes to the user's pictures instead.
    static var screenshotFolder: URL {
        URL.picturesDirectory.appending(path: "OpenSky")
    }

    /// Writes TGA content under the name `name` + `.bmp`, over an older file. See
    /// docs/skyrim/scripting/papyrus-session-natives.md. A name that points out of `folder`
    /// writes nothing.
    static func writeScreenshot(
        named name: String, renderer: any RendererPort, size: CGSize, folder: URL
    ) -> Bool {
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        let root = folder.standardizedFileURL
        let url = root.appending(path: name + ".bmp").standardizedFileURL
        guard
            !name.isEmpty, width > 0, height > 0,
            url.pathComponents.starts(with: root.pathComponents),
            let texture = attempt({ try renderer.renderOffscreen(width: width, height: height) })
        else { return false }
        let parent = url.deletingLastPathComponent()
        let files = FileManager.default
        attempt { try files.createDirectory(at: parent, withIntermediateDirectories: true) }
        return attempt {
            try FrameScreenshot.write(texture: texture, to: url, format: .tga)
        } != nil
    }
}
