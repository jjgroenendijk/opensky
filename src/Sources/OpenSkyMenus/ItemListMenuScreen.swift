// A menu screen over an `ItemListMenuModel`. The engine owns the selection: arrow keys
// move it and republish, accept acts on the selected row. A click in the movie acts on
// the row the movie's list selected.

import Foundation
import OpenSkyFormatsSWF
import OpenSkyInventoryInterface
public import OpenSkyMenusInterface

public class ItemListMenuScreen: MenuScreen<ItemListMovieEvent> {
    private(set) var model = ItemListMenuModel(categories: [])
    let moviePath: String
    let title: String
    let hint: String
    /// The 3D item beside the list; nil for a list without one.
    private let itemPreview: ItemPreviewControls?
    var layout: ItemListMovieLayout {
        .inventory
    }

    init(
        identifier: MenuIdentifier,
        movie: ItemListScreenMovie,
        menuMode: MenuModeController,
        layer: (movies: (any MenuMovieLoading)?, hud: (any MenuLayerOwner)?),
        world: (any MenuScreenWorld)?,
        itemPreview: ItemPreviewControls? = nil
    ) {
        self.itemPreview = itemPreview
        moviePath = movie.path
        title = movie.title
        hint = movie.hint
        super.init(
            identifier: identifier, movieReadsKeys: false, menuMode: menuMode,
            layer: layer, world: world
        )
    }

    func presentList() {
        itemPreview?.menuOpened()
        model = ItemListMenuModel(categories: loadCategories())
        present(
            path: moviePath,
            prepare: { [weak self] runtime in
                self?.prepareMovie(runtime) { self?.movie.post($0) }
            },
            activate: { [weak self] runtime in self?.activateMovie(runtime) }
        )
    }

    /// Reads the rows again after an action changed them.
    func reload() {
        model.replace(loadCategories())
        publish()
    }

    override func close() {
        super.close()
        itemPreview?.menuClosed(renderer: screenWorld?.renderer)
    }

    // MARK: - The 3D item

    override public func tick(now: Double) {
        super.tick(now: now)
        guard isOpen, let itemPreview, let renderer = screenWorld?.renderer else { return }
        itemPreview.tick(
            now: now, model: previewModel(), movie: movie.session, renderer: renderer
        )
    }

    /// The mouse turns the held item, and a zoomed item keeps the keys.
    override public func route(_ event: MenuInputEvent) {
        guard isOpen, let itemPreview else { return super.route(event) }
        if case let .pointer(right, down) = event {
            itemPreview.drag(right: right, down: down)
        } else if !itemPreview.zoomTakes(event, movie: movie.session) {
            super.route(event)
        }
    }

    override public func route(_ event: MenuPointerEvent) {
        guard itemPreview?.isZooming != true else { return }
        super.route(event)
    }

    public func lookStick(_ stick: SIMD2<Float>) {
        guard isOpen else { return }
        itemPreview?.lookStick(stick)
    }

    public func switchZoom() {
        guard isOpen else { return }
        itemPreview?.switchZoom(movie: movie.session)
    }

    /// The wheel goes to the movie, which scrolls a list or asks for a zoom step.
    public func scroll(steps: Float) {
        guard isOpen, itemPreview?.turnWheel(steps: steps, movie: movie.session) == true else {
            return
        }
        adoptMovieRow()
    }

    /// The model on screen and its zoom; nil while the menu is closed or shows none.
    public var previewReadout: InventoryMenuControlSnapshot.Preview? {
        isOpen ? itemPreview?.presenter.readout : nil
    }

    private func handleItemCall(_ event: ItemListMovieEvent) {
        switch event {
        case let .itemHeld(held): itemPreview?.presenter.preview.isHeld = held
        case let .zoomStep(step): itemPreview?.zoom(wheelStep: step, movie: movie.session)
        default: return
        }
    }

    override func handleKey(_ event: MenuInputEvent) {
        switch event {
        case .move(.up): model.moveRow(by: -1)
        case .move(.down): model.moveRow(by: 1)
        case .move(.left): model.moveCategory(by: -1)
        case .move(.right): model.moveCategory(by: 1)
        case .button(.accept): chooseSelected(.activate)
        case .button(.equip): chooseSelected(.rightAttack)
        case .button(.xButton), .button(.leftEquip): chooseSelected(.leftAttack)
        case .button(.cancel): requestClose()
        case .button(.yButton): runAuxiliary()
        case .pointer, .release, .activate: return
        }
    }

    override func handle(_ event: ItemListMovieEvent) {
        switch event {
        case .select:
            // Only a mouse press on a row makes the movie select it.
            adoptMovieRow()
            chooseSelected(.rightAttack)
        case .close:
            requestClose()
        case .aux:
            runAuxiliary()
        case let .sliderMoved(value):
            lastResult = slider(value, accepted: nil)
        case let .sliderClosed(value, accepted):
            lastResult = slider(value, accepted: accepted)
            reload()
        case .itemHeld, .zoomStep:
            handleItemCall(event)
        }
    }

    /// The row that the movie's list has selected becomes the engine's.
    private func adoptMovieRow() {
        var row: Int?
        movie.publish { [layout] in
            row = ItemListMenuMovieBridge.selectedRow(layout: layout, runtime: $0)
        }
        if let row {
            model.selectRow(row)
        }
    }

    private func runAuxiliary() {
        guard let text = auxiliary() else { return }
        lastResult = text
        reload()
    }

    private func chooseSelected(_ press: HandPress) {
        guard let row = model.selected else {
            lastResult = "No row selected"
            return
        }
        lastResult = choose(row, press)
        reload()
    }

    override func publishMovie(_ runtime: SWFMovieRuntime) {
        ItemListMenuMovieBridge.publish(model, layout: layout, runtime: runtime)
    }

    override var panel: MenuTextPanel {
        let category = model.categories.indices.contains(model.selectedCategory)
            ? model.categories[model.selectedCategory].label : ""
        return MenuTextPanel(
            title: "\(title): \(category)",
            lines: model.rows.map(\.line),
            selection: model.rows.isEmpty ? nil : model.selectedRow,
            hint: hint
        )
    }

    // MARK: - What a list screen sets

    func prepareMovie(
        _ runtime: SWFMovieRuntime,
        post: @escaping @MainActor @Sendable (ItemListMovieEvent) -> Void
    ) {
        ItemListMenuMovieBridge.prepare(runtime: runtime, onEvent: post)
    }

    func activateMovie(_ runtime: SWFMovieRuntime) {
        ItemListMenuMovieBridge.activate(runtime: runtime)
    }

    func loadCategories() -> [ItemListCategory] {
        []
    }

    /// The model of the selected row; nil shows none.
    func previewModel() -> ItemPreviewModel? {
        nil
    }

    /// The third button's action; nil when the screen has none.
    func auxiliary() -> String? {
        nil
    }

    /// The movie's slider moved (`accepted` nil) or closed; the readout text.
    func slider(_ value: Int, accepted: Bool?) -> String {
        "No slider"
    }

    /// The cancel key and the movie's close; a screen that asks first overrides it.
    func requestClose() {
        close()
    }

    /// Acts on `row`; the text for the readout. A list of things for the hands overrides it.
    func choose(_ row: ItemListRow, _ press: HandPress) -> String {
        choose(row, alternate: press == .leftAttack)
    }

    /// The same for a list with one more action. `alternate` is the second action key.
    func choose(_: ItemListRow, alternate _: Bool) -> String {
        "none"
    }
}

/// The movie an item list screen loads, and the title and hint of its text panel.
struct ItemListScreenMovie {
    let path: String
    let title: String
    let hint: String
}
