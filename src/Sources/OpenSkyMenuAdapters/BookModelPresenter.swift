// The app side of the 3D book: loads the model off the main actor, places it in front of
// the camera with the open and close glides, steps its graph on the wall clock, lights it,
// and asks the renderer for one movie page each frame. See docs/skyrim/ui/books.md#the-3d-book.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyGameData
public import OpenSkyMenus
public import OpenSkyMenusInterface
public import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources

/// Loads, shows, and puts away the 3D book for `BookMenuCoordinator`.
public final class BookModelPresenter: BookModelPresenting {
    private enum Phase {
        case loading(path: String, start: BookGlideStart?)
        case shown(Shown)
        case failed(path: String, reason: String)
    }

    private struct Shown {
        let path: String
        let rig: BookModelRig
        let start: BookGlideStart?
        var framesSinceLoad = 0
        var glideStart: Double?
        var closeStart: Double?
        /// The point the book is centred on, taken from the pose until the glide ends.
        var centring: SIMD3<Float>?
    }

    private let renderer: () -> (any RendererPort)?
    private let files: () -> (any GameFileSource)?
    private let load: @Sendable (any GameFileSource, String) throws -> LoadedBookModel
    private var loader: AssetLoader<String, LoadedBookModel>?
    private var textures: TextureLibrary?
    private var phase: Phase?
    private var lastTick: Double?

    public init(
        renderer: @escaping () -> (any RendererPort)?,
        files: @escaping () -> (any GameFileSource)?,
        load: @escaping @Sendable (any GameFileSource, String) throws -> LoadedBookModel = {
            try LoadedBookModel.load(files: $0, meshPath: $1)
        }
    ) {
        self.renderer = renderer
        self.files = files
        self.load = load
    }

    public func open(modelPath: String, start: BookGlideStart?) {
        hide()
        guard let path = InventoryItemPreview.meshPath(modelPath), let files = files() else {
            return
        }
        if loader == nil {
            let load = load
            loader = AssetLoader { try load(files, $0) }
        }
        loader?.prefetch(path)
        phase = .loading(path: path, start: start)
    }

    public var isFlipping: Bool {
        guard case let .shown(shown) = phase else { return false }
        return shown.rig.isFlipping
    }

    public var isOpening: Bool {
        guard case let .shown(shown) = phase, shown.closeStart == nil else { return false }
        guard let glideStart = shown.glideStart, let lastTick else { return true }
        return lastTick - glideStart < BookModelPlacement.glideSeconds
    }

    public var isPresent: Bool {
        switch phase {
        case .loading, .shown: true
        case .failed, nil: false
        }
    }

    public func turned(forward: Bool) {
        guard case let .shown(shown) = phase else { return }
        shown.rig.send(forward ? "PageForward" : "PageBack")
    }

    public func close() {
        switch phase {
        case .loading, .failed:
            phase = nil
        case var .shown(shown):
            guard shown.closeStart == nil else { return }
            shown.rig.send("Close")
            shown.closeStart = lastTick ?? 0
            phase = .shown(shown)
        case nil:
            return
        }
    }

    public func tick(now: Double) {
        let delta = Float(min(max(now - (lastTick ?? now), 0), BookModelPlacement.longestStep))
        lastTick = now
        switch phase {
        case let .loading(path, start):
            finishLoading(path, start: start, now: now)
        case var .shown(shown):
            step(&shown, now: now, delta: delta)
        case .failed, nil:
            return
        }
    }

    public var readout: BookModelReadout? {
        switch phase {
        case let .loading(path, _):
            return BookModelReadout(
                modelPath: path,
                phase: .loading,
                isNote: false,
                isFlipping: false
            )
        case let .failed(path, reason):
            return BookModelReadout(
                modelPath: path, phase: .failed, isNote: false, isFlipping: false,
                failure: reason
            )
        case let .shown(shown):
            let stage: BookModelReadout.Phase = shown.closeStart != nil ? .closing
                : shown.glideStart == nil ? .opening : .open
            var readout = BookModelReadout(
                modelPath: shown.path, phase: stage, isNote: shown.rig.isNote,
                isFlipping: shown.rig.isFlipping, lastPageDrawn: renderer()?.lastBookPageDrawn
            )
            readout.posedBones = shown.rig.animation.lastUpdatedBoneCount
            readout.graphState = shown.rig.stateName
            return readout
        case nil:
            return nil
        }
    }

    private func finishLoading(_ path: String, start: BookGlideStart?, now: Double) {
        guard let loader, let renderer = renderer(), let files = files() else { return }
        loader.drain()
        switch loader.state(of: path) {
        case .loading:
            return
        case let .failed(failure):
            phase = .failed(path: path, reason: failure.reason)
        case let .ready(loaded):
            do {
                let library = try textures ?? TextureLibrary(
                    fileSystem: files, device: renderer.device
                )
                textures = library
                let pages = try renderer.makeBookPageTargets(
                    paper: loaded.paperTexture.map { library.texture(key: $0, usage: .color) },
                    textRect: BookPageTargets.textRect(
                        uvMin: loaded.pageTextUV?.min, uvMax: loaded.pageTextUV?.max
                    )
                )
                let rig = try BookModelRig(
                    loaded, device: renderer.device, files: files, textures: library.provider,
                    pages: pages.pages
                )
                rig.send("Open")
                try renderer.setBookModel(rig, pages: pages)
                var shown = Shown(path: path, rig: rig, start: start)
                step(&shown, now: now, delta: 0)
            } catch {
                phase = .failed(path: path, reason: String(describing: error))
            }
        }
    }

    private func step(_ shown: inout Shown, now: Double, delta: Float) {
        guard let renderer = renderer() else { return }
        let rig = shown.rig
        rig.step(deltaTime: delta)
        shown.framesSinceLoad += 1
        if shown.glideStart == nil, shown.framesSinceLoad > BookModelPlacement.openDelayFrames {
            shown.glideStart = now
        }
        let aspectRatio = renderer.drawableAspectRatio
        let start = BookModelPlacement.start(
            inventoryTurn: rig.inventoryTurn, world: shown.start
        )
        let placed = BookModelPlacement.placed(
            isNote: rig.isNote, inventoryTurn: rig.inventoryTurn, aspectRatio: aspectRatio
        )
        let glide = BookModelPlacement.glideSeconds
        // A book is centred on its posed box during the opening glide, weighted in; a note
        // is not. The game moves the book only while it glides, so the centre then holds.
        let gliding = shown.glideStart.map { now - $0 < glide } ?? true
        if shown.centring == nil || (gliding && shown.closeStart == nil) {
            shown.centring = rig.isNote ? .zero : rig.posedCentre
        }
        let centring = shown.centring ?? .zero
        let pose: BookModelPlacement.Pose
        if let closeStart = shown.closeStart {
            guard now - closeStart < glide else {
                hide()
                return
            }
            let eased = BookModelPlacement.ease(Float((now - closeStart) / glide))
            pose = BookModelPlacement.blend(placed.centred(on: centring), start, eased: eased)
        } else {
            let share = shown.glideStart.map { Float((now - $0) / glide) } ?? 0
            let eased = BookModelPlacement.ease(share)
            pose = BookModelPlacement.blend(start, placed, eased: eased)
                .centred(on: centring * eased)
        }
        rig.place(pose.matrix)
        renderer.bookModelCamera = BookModelPlacement.camera(aspectRatio: aspectRatio)
        renderer.bookModelLights = BookModelPlacement.lights
        if shown.closeStart == nil {
            drawPages(renderer)
        }
        phase = .shown(shown)
    }

    /// All four page targets every frame, as the game draws them: the movie shows each
    /// page in turn, and the renderer builds the page from that state.
    private func drawPages(_ renderer: any RendererPort) {
        for page in 0 ..< BookPageTargets.count {
            attempt {
                try renderer
                    .updateSWFRuntime { BookMenuMovieBridge.showPage(atOffset: page, runtime: $0) }
            }
            renderer.drawBookPage(page)
        }
    }

    private func hide() {
        if case .shown = phase {
            attempt { try renderer()?.setBookModel(nil, pages: nil) }
        }
        phase = nil
    }
}
