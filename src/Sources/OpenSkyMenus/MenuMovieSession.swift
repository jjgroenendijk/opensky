// The movie half of every vanilla menu: it takes the one SWF layer from the HUD,
// brings the movie up when it is decoded, and hands the layer back on stop. A
// failure becomes `error`, never a thrown error out of a control action.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyRendering

/// What one menu does to its movie during bring-up.
public struct MenuMovie {
    public var path: String
    /// Frames the movie's own fade needs to settle.
    public var activationTicks: Int
    public var adaptScene: (SWFMovieScene) -> SWFMovieScene
    public var prepare: ((SWFMovieRuntime) -> Void)?
    /// Throws to refuse a movie that came up wrong; the layer then goes back.
    public var activate: (SWFMovieRuntime) throws -> Void
    /// Runs after the activation ticks, for the first publish.
    public var didLoad: () -> Void

    public init(
        path: String,
        activationTicks: Int = 0,
        adaptScene: @escaping (SWFMovieScene) -> SWFMovieScene = { $0 },
        prepare: ((SWFMovieRuntime) -> Void)? = nil,
        activate: @escaping (SWFMovieRuntime) throws -> Void = { _ in },
        didLoad: @escaping () -> Void = {}
    ) {
        self.path = path
        self.activationTicks = activationTicks
        self.adaptScene = adaptScene
        self.prepare = prepare
        self.activate = activate
        self.didLoad = didLoad
    }
}

/// A movie the menu refused after bring-up, with the readout text.
struct MenuMovieRefusal: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

/// One menu's hold on the SWF layer. Each start cancels an older request, so a
/// movie decoded late opens only for the newest open.
public final class MenuMovieSession {
    public private(set) var isLoaded = false
    public private(set) var error: String?
    /// The characters a typed name may use in the shown movie; nil keeps every name.
    public private(set) var validNameCharacters: String?
    /// The language whose characters a typed name may also use.
    public private(set) var nameLanguage = ""
    /// The movie requested last, loaded or not; nil after `stop()`.
    public private(set) var path: String?
    public private(set) var holdsLayer = false
    private var request = 0
    private let movies: (any MenuMovieLoading)?
    private let hud: (any MenuLayerOwner)?
    private let renderer: () -> (any RendererPort)?
    private let label: String
    private let logger: EngineLogger?
    private var framePacer = MenuMovieFramePacer()
    /// The movie last started, to start again when the layer comes back.
    private var lastMovie: MenuMovie?
    private var lastWanted: () -> Bool = { true }

    public init(
        movies: (any MenuMovieLoading)?,
        hud: (any MenuLayerOwner)?,
        label: String,
        logger: EngineLogger? = nil,
        renderer: @escaping () -> (any RendererPort)?
    ) {
        self.movies = movies
        self.hud = hud
        self.label = label
        self.logger = logger
        self.renderer = renderer
    }

    /// A session that logs its failures under `logCategory`.
    convenience init(
        movies: (any MenuMovieLoading)?,
        hud: (any MenuLayerOwner)?,
        label: String,
        logCategory: String,
        renderer: @escaping () -> (any RendererPort)?
    ) {
        let logger = EngineLogger(subsystem: "nl.jjgroenendijk.opensky", category: logCategory)
        self.init(movies: movies, hud: hud, label: label, logger: logger, renderer: renderer)
    }

    /// The renderer while the movie is up, for sending it input.
    public var loadedRenderer: (any RendererPort)? {
        isLoaded ? renderer() : nil
    }

    var runtime: SWFMovieRuntime? {
        loadedRenderer?.swfRuntime
    }

    /// Takes the layer before the movie is asked for, so the movie of the menu below leaves
    /// the screen at once.
    func takeLayer() {
        guard let hud, !holdsLayer else { return }
        hud.takeLayer(for: self)
        holdsLayer = true
        attempt { try renderer()?.setSWFMovie(nil) }
    }

    public func start(_ movie: MenuMovie, while isWanted: @escaping () -> Bool = { true }) {
        guard let hud, let movies, renderer() != nil, movies.isAvailable else {
            isLoaded = false
            error = "No game data located."
            return
        }
        if !holdsLayer {
            hud.takeLayer(for: self)
            holdsLayer = true
        }
        lastMovie = movie
        lastWanted = isWanted
        path = movie.path
        isLoaded = false
        request += 1
        let current = request
        movies.request(movie.path, while: { [weak self] in
            self?.request == current
        }, then: { [weak self] result in
            guard isWanted() else { return }
            self?.show(result, movie: movie)
        })
    }

    /// Starts the movie at `path` with these bring-up steps.
    func start(
        path: String,
        activationTicks: Int,
        prepare: ((SWFMovieRuntime) -> Void)?,
        activate: @escaping (SWFMovieRuntime) throws -> Void
    ) {
        start(MenuMovie(
            path: path, activationTicks: activationTicks, prepare: prepare, activate: activate
        ))
    }

    /// Steps the loaded movie at its own frame rate, so its fades and timers run.
    /// False without a loaded movie; the pacer then starts over.
    @discardableResult
    public func advance(now: Double) -> Bool {
        guard let renderer = loadedRenderer else {
            framePacer = MenuMovieFramePacer()
            return false
        }
        let rate = Double(renderer.swfRuntime?.movie.frameRate ?? 0)
        do {
            for _ in 0 ..< framePacer.ticks(at: now, frameRate: rate) where isLoaded {
                try renderer.advanceSWFRuntime()
            }
        } catch {
            record(error)
        }
        return true
    }

    /// Cancels a pending movie and gives the layer back to the HUD.
    public func stop() {
        request += 1
        path = nil
        isLoaded = false
        guard holdsLayer else { return }
        holdsLayer = false
        error = nil
        lastMovie = nil
        hud?.release(by: self)
    }

    /// Applies `body` to the live movie. Without a movie it does nothing.
    public func publish(_ body: (SWFMovieRuntime) -> Void) {
        guard let renderer = loadedRenderer else { return }
        do {
            try renderer.updateSWFRuntime(body)
        } catch {
            record(error)
        }
    }

    public func record(_ error: any Error) {
        self.error = String(describing: error)
        logger?.error("[ERROR] \(label): \(String(describing: error), privacy: .public)")
    }

    private func show(_ result: Result<SWFMovieScene, AssetLoadFailure>, movie: MenuMovie) {
        guard let renderer = renderer() else { return }
        do {
            let scene = try movie.adaptScene(result.get())
            validNameCharacters = scene.validNameCharacters
            nameLanguage = scene.nameLanguage
            guard try renderer.startMenuMovie(scene, prepare: movie.prepare) else {
                isLoaded = false
                error = "SWF runtime unavailable."
                return
            }
            var refusal: (any Error)?
            try renderer.updateSWFRuntime { runtime in
                do {
                    try movie.activate(runtime)
                } catch {
                    refusal = error
                }
            }
            if let refusal {
                stop()
                error = String(describing: refusal)
                return
            }
            for _ in 0 ..< movie.activationTicks {
                try renderer.advanceSWFRuntime()
            }
            isLoaded = true
            error = nil
            movie.didLoad()
        } catch {
            isLoaded = false
            record(error)
        }
    }
}

extension MenuMovieSession: MenuLayerHolder {
    /// The movie above stopped: this menu's movie starts again and republishes on load.
    public func reclaimLayer() {
        guard holdsLayer, let movie = lastMovie else { return }
        start(movie, while: lastWanted)
    }

    public func layerCovered() {
        request += 1
        isLoaded = false
    }
}
