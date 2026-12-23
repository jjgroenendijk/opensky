// The vanilla main menu movie, its Load list included. A movie that does not load
// leaves the engine rows in charge and a readout, never a thrown error.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
import OpenSkyRendering

extension TitleMenuCoordinator {
    static let movieLogger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "Menus"
    )
    func startMovie() {
        let hasSaves = entries.contains(.resume)
        movie.start(MenuMovie(
            path: TitleMenuMovieBridge.moviePath,
            activationTicks: TitleMenuMovieBridge.activationTicks,
            adaptScene: { scene in
                scene.addingImageSlot(
                    TitleMenuLoadBridge.screenshotSlot,
                    width: TitleMenuLoadBridge.screenshotWidth,
                    height: TitleMenuLoadBridge.screenshotHeight
                )
            },
            prepare: { [weak self] runtime in
                TitleMenuMovieBridge.prepare(runtime: runtime) { [weak self] request in
                    self?.pendingRequest = request
                }
                TitleMenuLoadBridge.prepare(runtime: runtime) { [weak self] call in
                    self?.pendingLoadCalls.append(call)
                }
            },
            activate: { [weak self] runtime in
                let version = (self?.world?.titleSettings ?? .vanilla).versionText
                TitleMenuMovieBridge.activate(
                    runtime: runtime,
                    hasSaves: hasSaves,
                    version: version
                )
            },
            didLoad: { [weak self] in self?.world?.showTitleBackdrop(true) }
        ))
    }

    func stopMovie() {
        movie.stop()
        pendingRequest = nil
        pendingLoadCalls = []
        world?.showTitleBackdrop(false)
    }

    func routeMovie(_ event: MenuInputEvent, renderer: any RendererPort) {
        routeMovie(renderer: renderer) { TitleMenuMovieBridge.handleTitle(event, runtime: $0) }
    }

    /// The movie hit tests the pointer itself. The engine rows have no layout to
    /// hit, so without the movie a pointer event does nothing.
    public func route(_ event: MenuPointerEvent) {
        guard isOpen, loadPage == nil, movieLoaded, let renderer = world?.renderer else { return }
        routeMovie(renderer: renderer) { TitleMenuMovieBridge.handle(event, runtime: $0) }
    }

    private func routeMovie(renderer: any RendererPort, _ inject: (SWFMovieRuntime) -> Void) {
        do {
            try renderer.updateSWFRuntime(inject)
        } catch {
            movie.record(error)
        }
        answerLoadCalls(renderer: renderer)
        guard let request = pendingRequest else { return }
        pendingRequest = nil
        apply(request)
    }

    /// The row the movie picked. Load runs in the movie (`answerLoadCalls`).
    func apply(_ request: TitleMenuMovieBridge.Request) {
        switch request {
        case .resume: askContinue()
        case .continueLastSaved: activate(.resume)
        case .new: askNewGame()
        case .startNewGame: activate(.new)
        case .quit: activate(.quit)
        case .credits:
            showCredits()
        }
    }

    /// The movie shows `sConfirmNew` and calls `StartNewGame` on yes. Without a movie
    /// there is no question, and New starts at once.
    private func askNewGame() {
        let text = (world?.titleSettings ?? .vanilla).confirmNewText
        ask(text, callback: TitleMenuMovieBridge.confirmNewGameCallback, otherwise: .new)
    }

    /// The game asks `sConfirmContinue` only while a game is in progress, because only
    /// then can progress be lost. The movie calls `ContinueLastSavedGame` on yes.
    private func askContinue() {
        guard gameStarted else {
            activate(.resume)
            return
        }
        let text = (world?.titleSettings ?? .vanilla).confirmContinueText
        ask(text, callback: TitleMenuMovieBridge.confirmContinueCallback, otherwise: .resume)
    }

    private func ask(_ text: String, callback: String, otherwise entry: TitleMenuEntry) {
        guard movieLoaded, let renderer = world?.renderer else {
            activate(entry)
            return
        }
        do {
            try renderer.updateSWFRuntime {
                $0.callMovie(callback, arguments: [.string(text)])
            }
            lastResult = "Asked: \(text)"
        } catch {
            movie.record(error)
            activate(entry)
        }
    }
}
