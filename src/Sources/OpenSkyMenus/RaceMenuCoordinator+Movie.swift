// The vanilla race menu movie. A movie that does not load leaves the engine rows
// in charge and a readout, never a thrown error.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
import OpenSkyRendering

extension RaceMenuCoordinator {
    func startMovie() {
        movie.start(MenuMovie(
            path: RaceMenuMovieBridge.moviePath,
            prepare: { [weak self] runtime in
                RaceMenuMovieBridge.prepare(runtime: runtime) { [weak self] request in
                    self?.pendingMovieRequests.append(request)
                }
            },
            activate: { [weak self] runtime in
                guard RaceMenuMovieBridge.listsBuilt(runtime: runtime) else {
                    throw MenuMovieRefusal(
                        "The movie's lists did not build; the engine rows are in charge."
                    )
                }
                RaceMenuMovieBridge.setPlatform(runtime: runtime)
                if let model = self?.model {
                    RaceMenuMovieBridge.publish(model, runtime: runtime)
                }
                self?.namesFieldPending = self?.isNamingToFinish == true
            }
        ), while: { [weak self] in self?.model != nil })
    }

    func stopMovie() {
        movie.stop()
        pendingMovieRequests = []
    }

    func routeMovie(_ event: MenuInputEvent, renderer: any RendererPort) {
        do {
            try renderer.updateSWFRuntime { RaceMenuMovieBridge.handle(event, runtime: $0) }
        } catch {
            movie.record(error)
        }
        applyMovieRequests(renderer: renderer)
    }

    /// The cursor drives the movie's lists and sliders, as in the game.
    public func route(_ event: MenuPointerEvent) {
        guard !isClosing else { return }
        lookPointer(event)
        guard movieLoaded, let renderer = world?.renderer else {
            if event.phase == .pressed, !movieIsComing {
                route(.button(.accept))
            }
            return
        }
        do {
            try renderer.updateSWFRuntime { TitleMenuMovieBridge.handle(event, runtime: $0) }
        } catch {
            movie.record(error)
        }
        applyMovieRequests(renderer: renderer)
    }

    /// Steps the movie, then applies what it asked for in those frames.
    public func tick(now: Double) {
        guard movieLoaded, let renderer = world?.renderer else {
            framePacer = MenuMovieFramePacer()
            return
        }
        showPendingNameField(renderer: renderer)
        repeatErase(now: now)
        let rate = Double(renderer.swfRuntime?.movie.frameRate ?? 0)
        do {
            for _ in 0 ..< framePacer.ticks(at: now, frameRate: rate) {
                try renderer.advanceSWFRuntime()
            }
        } catch {
            movie.record(error)
        }
        applyMovieRequests(renderer: renderer)
    }

    /// The movie's slider, race, and name changes reach the head at once. A race or
    /// sex change brings new options, and a new preset or mask moves other sliders, so
    /// those send the sliders again.
    func applyMovieRequests(renderer: (any RendererPort)?) {
        guard var model, !pendingMovieRequests.isEmpty else { return }
        let requests = pendingMovieRequests
        pendingMovieRequests = []
        let rows = model.rows
        var done = false
        var answers: [String?] = []
        var republish = false
        for request in requests {
            let before = (model.identity.race, model.identity.isFemale)
            switch request {
            case let .race(index): model.selectRace(at: index)
            case let .slider(id, value):
                guard rows.indices.contains(id) else { continue }
                model.set(rows[id], to: Float(value))
                republish = republish || Self.movesOtherSliders(rows[id])
            case let .name(name): answers.append(name)
            case let .zoom(zoomIn): isZoomedIn = zoomIn
            case .done: done = true
            }
            republish = refreshOptions(&model, before: before) || republish
        }
        if let previous = self.model?.identity, model.identity != previous {
            show(model.identity, after: previous)
        }
        self.model = model
        attempt {
            try renderer?.updateSWFRuntime { runtime in
                if republish {
                    RaceMenuMovieBridge.publishSliders(model, runtime: runtime)
                }
                RaceMenuMovieBridge.finishChange(runtime: runtime)
            }
        }
        answers.forEach(takeFieldAnswer)
        if done {
            requestDone()
        }
    }

    static func movesOtherSliders(_ row: RaceMenuRow) -> Bool {
        switch row {
        case .headPreset, .tintMask, .sex: true
        default: false
        }
    }

    /// After a race or sex change the menu offers that race's choices. True when
    /// the options changed.
    func refreshOptions(_ model: inout RaceMenuModel, before: (FormID, Bool)) -> Bool {
        guard (model.identity.race, model.identity.isFemale) != before else { return false }
        let options = world?.raceMenuOptions(
            race: model.identity.race, isFemale: model.identity.isFemale
        )
        model.setOptions(options ?? .empty)
        return true
    }
}
