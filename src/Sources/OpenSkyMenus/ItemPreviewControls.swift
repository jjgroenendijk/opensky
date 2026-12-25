// The 3D item of one item menu: what it shows, how the player turns and zooms it, and what
// its movie hears of that. Every item menu has one. See docs/skyrim/ui/item-preview.md.

public import OpenSkyFormatsESM
import OpenSkyFormatsSWF
public import OpenSkyMenusInterface
public import OpenSkyRendering

/// The model a menu shows for its selected row.
nonisolated public struct ItemPreviewModel: Equatable, Sendable {
    /// Relative to `meshes\`.
    public let path: String
    /// A light item, such as a torch, does not turn or zoom.
    public let isLight: Bool
    /// Stands in for the menu's own style; nil keeps that.
    let style: ItemPreviewStyle?

    public init(path: String, isLight: Bool = false, style: ItemPreviewStyle? = nil) {
        self.path = path
        self.isLight = isLight
        self.style = style
    }
}

/// Where an item menu asks for the model of its selected row.
public protocol ItemPreviewWorld: MenuScreenWorld {
    /// The model the item menus show for `item`.
    func previewModel(ofItem item: FormID) -> ItemPreviewModel?
    /// The model of a spell's, shout's, or effect's menu display object.
    func modelPath(ofDisplayObject object: ResolvedFormID) -> String?
}

/// The look options that also say how the mouse turns the item.
nonisolated public struct ItemPreviewLook: Equatable, Sendable {
    public let sensitivity: Double
    public let invertsTilt: Bool

    public init(sensitivity: Double, invertsTilt: Bool) {
        self.sensitivity = sensitivity
        self.invertsTilt = invertsTilt
    }
}

public final class ItemPreviewControls {
    public let presenter: InventoryItemPreviewPresenter
    /// The movie's last `UpdateItem3D`; nil while it has not called, which shows the item.
    public var movieShowsItem: Bool?
    private let menuStyle: ItemPreviewStyle
    private let look: () -> ItemPreviewLook
    /// The part of a wheel step a trackpad has turned so far.
    private var wheelRest: Float = 0

    public init(presenter: InventoryItemPreviewPresenter, look: @escaping () -> ItemPreviewLook) {
        self.presenter = presenter
        menuStyle = presenter.style
        self.look = look
    }

    /// The menu opened: no kept models and no zoom.
    public func menuOpened() {
        presenter.preview = InventoryItemPreview()
        movieShowsItem = nil
        wheelRest = 0
    }

    /// A book opens over the menu: the item leaves the screen until the menu shows again.
    public func putAway(renderer: (any RendererPort)?) {
        presenter.preview.isHeld = false
        presenter.hide(from: renderer)
    }

    public func menuClosed(renderer: (any RendererPort)?) {
        presenter.hide(from: renderer)
    }

    /// One frame of the open menu: shows `model`, turns and zooms it, and tells the movie of
    /// each turn when `reportsTurns` says so.
    public func tick(
        now: Double, model: ItemPreviewModel?, movie: MenuMovieSession,
        renderer: any RendererPort, reportsTurns: Bool = false
    ) {
        // Without a movie the selected row always shows.
        let shown = movie.loadedRenderer == nil || movieShowsItem != false ? model : nil
        let look = look()
        presenter.style = shown?.style ?? menuStyle
        presenter.preview.show(
            shown?.path, isLight: shown?.isLight == true || !presenter.style.turns
        )
        presenter.preview.tick(
            now: now, lookSetting: look.sensitivity, invertsTilt: look.invertsTilt
        )
        let turns = presenter.preview.takeTurns()
        if reportsTurns, turns > 0 {
            movie.publish { InventoryMenuMovieBridge.itemRotated(turns: turns, runtime: $0) }
        }
        presenter.draw(on: renderer)
    }

    // MARK: - Turning

    public func lookStick(_ stick: SIMD2<Float>) {
        presenter.preview.tilt(stick: stick)
    }

    /// A mouse move, which turns the item while the movie says that it is held.
    public func drag(right: Float, down: Float) {
        presenter.preview.drag(right: right, down: down, lookSetting: look().sensitivity)
    }

    // MARK: - Zoom

    public var isZooming: Bool {
        presenter.preview.isZooming
    }

    public func switchZoom(movie: MenuMovieSession) {
        zoom(movie: movie) { $0.switchZoom() }
    }

    /// The movie's `ZoomItemModel`: one step of the wheel over the item.
    public func zoom(wheelStep step: Int, movie: MenuMovieSession) {
        zoom(movie: movie) { $0.zoom(wheelStep: step) }
    }

    /// An accepted zoom also switches the movie's fade.
    private func zoom(movie: MenuMovieSession, _ change: (inout InventoryItemPreview) -> Bool) {
        guard presenter.style.zooms, presenter.isShown, change(&presenter.preview) else { return }
        movie.publish { InventoryMenuMovieBridge.toggleFade(runtime: $0) }
    }

    /// True for a key the menu does not get: while the zoom moves and while the menu is
    /// faded out. Fully zoomed in, Cancel zooms out.
    public func zoomTakes(_ event: MenuInputEvent, movie: MenuMovieSession) -> Bool {
        guard presenter.style.zooms else { return false }
        if isZooming {
            return true
        }
        if presenter.preview.isZoomedIn {
            if event == .button(.cancel) {
                switchZoom(movie: movie)
            }
            return true
        }
        guard let runtime = movie.loadedRenderer?.swfRuntime else { return false }
        return !InventoryMenuMovieBridge.isFadedIn(runtime: runtime)
    }

    /// Whole steps of the wheel go to the movie, which scrolls a list or asks for a zoom step.
    /// False while no whole step has come together, and while the zoom moves.
    public func turnWheel(steps: Float, movie: MenuMovieSession) -> Bool {
        guard !isZooming else { return false }
        wheelRest += steps
        let whole = wheelRest.rounded(.towardZero)
        guard whole != 0 else { return false }
        wheelRest -= whole
        movie.publish { InventoryMenuMovieBridge.turnWheel(steps: Int(whole), runtime: $0) }
        return true
    }
}
