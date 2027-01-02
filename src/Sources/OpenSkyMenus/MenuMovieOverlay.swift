// A menu's second movie, drawn over its main one on the renderer's overlay layer.
// Each start cancels an older request, so a movie decoded late shows only for the
// newest open. The layer is shared, so a movie that another menu replaced is left alone.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyRendering

public final class MenuMovieOverlay {
    /// The movie this menu started.
    private var runtime: SWFMovieRuntime?
    private var request = 0
    private var framePacer = MenuMovieFramePacer()
    private var frameRate = 0.0
    private let movies: (any MenuMovieLoading)?
    private let renderer: () -> (any RendererPort)?

    public init(movies: (any MenuMovieLoading)?, renderer: @escaping () -> (any RendererPort)?) {
        self.movies = movies
        self.renderer = renderer
    }

    /// Whether this menu's movie is on the layer. A movie another menu shows after it ends it.
    public var isLoaded: Bool {
        runtime.map { renderer()?.swfOverlayRuntime === $0 } ?? false
    }

    /// `activate` runs once the movie is up; `prepare` runs before it starts.
    public func start(
        path: String,
        prepare: ((SWFMovieRuntime) -> Void)? = nil,
        activate: @escaping (SWFMovieRuntime) -> Void
    ) {
        stop()
        guard let movies, movies.isAvailable else { return }
        let current = request
        movies.request(path, while: { [weak self] in
            self?.request == current
        }, then: { [weak self] result in
            self?.show(result, prepare: prepare, activate: activate)
        })
    }

    public func stop() {
        request += 1
        framePacer = MenuMovieFramePacer()
        let isShown = isLoaded
        runtime = nil
        guard isShown else { return }
        record { try $0.setSWFOverlay(nil) }
    }

    /// Steps the movie at its own frame rate, so a fade lasts as long as in the game
    /// whatever the render rate.
    public func tick(now: Double) {
        guard isLoaded else { return }
        for _ in 0 ..< framePacer.ticks(at: now, frameRate: frameRate) where isLoaded {
            step()
        }
    }

    /// Moves the movie on by `seconds` of the caller's own clock.
    func advance(by seconds: Double) {
        guard isLoaded else { return }
        for _ in 0 ..< framePacer.ticks(after: seconds, frameRate: frameRate) where isLoaded {
            step()
        }
    }

    /// One movie frame, for a menu that paces its movies itself.
    public func step() {
        guard isLoaded else { return }
        record { try $0.advanceSWFOverlay() }
    }

    /// Applies one engine change to the running movie.
    public func update(_ body: (SWFMovieRuntime) -> Void) {
        guard isLoaded else { return }
        record { try $0.updateSWFOverlay(body) }
    }

    private func show(
        _ result: Result<SWFMovieScene, AssetLoadFailure>,
        prepare: ((SWFMovieRuntime) -> Void)?,
        activate: @escaping (SWFMovieRuntime) -> Void
    ) {
        record { renderer in
            guard let runtime = try renderer.setSWFOverlay(result.get(), prepare: prepare) else {
                return
            }
            frameRate = Double(runtime.movie.frameRate)
            self.runtime = runtime
            try renderer.updateSWFOverlay(activate)
        }
    }

    private func record(_ body: (any RendererPort) throws -> Void) {
        guard let renderer = renderer() else { return }
        do {
            try body(renderer)
        } catch {
            Self.logger
                .error("menu overlay movie failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "MenuMovieOverlay"
    )
}
