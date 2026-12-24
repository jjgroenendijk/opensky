// Shows the item preview: loads its model, places it in the interface scene each frame, and
// says where a book opened from it starts its glide. See docs/skyrim/ui/item-preview.md.

import OpenSkyFormatsCore
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyRendering

public final class InventoryItemPreviewPresenter {
    public var preview = InventoryItemPreview()
    public internal(set) var style: ItemPreviewStyle
    private let files: () -> (any GameFileSource)?
    private let loadsAtOnce: Bool
    private var source: InventoryItemPreviewSource?
    private var shown: (rig: ItemModelRig, pose: BookModelPlacement.Pose)?

    /// `loadsAtOnce` loads a model inside the frame, for tests.
    public init(
        style: ItemPreviewStyle = .items, files: @escaping () -> (any GameFileSource)?,
        loadsAtOnce: Bool = false
    ) {
        self.style = style
        self.files = files
        self.loadsAtOnce = loadsAtOnce
    }

    /// Whether the model is in and on screen; a zoom needs that.
    public var isShown: Bool {
        shown != nil
    }

    /// The model on screen and its zoom; nil while none shows.
    public var readout: InventoryMenuControlSnapshot.Preview? {
        guard isShown, let path = preview.modelPath else { return nil }
        return .init(modelPath: path, zoom: preview.zoom)
    }

    /// Where a book opened from the preview starts its glide.
    public var glideStart: BookGlideStart {
        shown.map {
            .preview(origin: $0.pose.position, turn: $0.pose.rotation, scale: $0.pose.scale)
        } ?? .noPreview
    }

    /// Places the preview's model for this frame, or takes it away when there is none.
    public func draw(on renderer: any RendererPort) {
        guard
            let path = preview.modelPath,
            let rig = loadedSource()?.rig(path, device: renderer.device)
        else {
            hide(from: renderer)
            return
        }
        let aspectRatio = renderer.drawableAspectRatio
        let pose = style.standsByOrigin
            ? ItemPreviewPlacement.originPose(
                of: rig.body, isMagicMenu: style == .magic, aspectRatio: aspectRatio
            )
            : ItemPreviewPlacement.pose(
                of: rig.body, turn: preview.turn, zoom: preview.zoom, aspectRatio: aspectRatio
            )
        rig.place(pose.matrix)
        if shown?.rig !== rig {
            do {
                try renderer.setBookModel(rig, pages: nil)
            } catch {
                hide(from: renderer)
                return
            }
        }
        shown = (rig, pose)
        renderer.bookModelCamera = BookModelPlacement.camera(aspectRatio: aspectRatio)
        renderer.bookModelLights = style.lights
        renderer.isBookModelUnderMenu = style.isUnderMenu
    }

    /// Takes the model off the screen. The 3D book may use the same place next.
    public func hide(from renderer: (any RendererPort)?) {
        guard shown != nil else { return }
        shown = nil
        attempt { try renderer?.setBookModel(nil, pages: nil) }
    }

    private func loadedSource() -> InventoryItemPreviewSource? {
        if source == nil {
            source = files().map {
                InventoryItemPreviewSource(files: $0, immediate: loadsAtOnce)
            }
        }
        return source
    }
}
