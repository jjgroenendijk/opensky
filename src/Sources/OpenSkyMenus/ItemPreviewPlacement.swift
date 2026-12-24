// Where the previewed item stands in the interface scene, how big it is, and how it is
// turned. See docs/skyrim/ui/item-preview.md#place.

public import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
public import OpenSkyRenderCore
public import simd

/// What the pose needs from a loaded model.
nonisolated public struct ItemPreviewBody: Equatable, Sendable {
    /// The model's sphere before any turn or scale.
    public let sphere: BoundingSphere
    public let marker: NIFInventoryMarker?

    public init(sphere: BoundingSphere, marker: NIFInventoryMarker? = nil) {
        self.sphere = sphere
        self.marker = marker
    }
}

/// How one item menu shows its model. See docs/skyrim/ui/item-preview.md#in-each-menu.
nonisolated public enum ItemPreviewStyle: Equatable, Sendable {
    /// The inventory, container, barter, and gift menus.
    case items
    /// The crafting menus, which have no zoom.
    case crafting
    /// An effect in the enchanting menu's list: the model's own origin at the inventory's
    /// place, without turn or zoom.
    case effect
    /// The magic menu: the model's own origin at its own place, without light, turn, or zoom.
    case magic

    var zooms: Bool {
        self == .items
    }

    var turns: Bool {
        !standsByOrigin
    }

    /// The model's own origin stands at the place, not the centre of its bounds.
    var standsByOrigin: Bool {
        self == .magic || self == .effect
    }

    /// The menu's movie draws over the model.
    var isUnderMenu: Bool {
        standsByOrigin
    }

    var lights: [RenderPointLight] {
        self == .magic ? [] : ItemPreviewPlacement.lights
    }
}

nonisolated public enum ItemPreviewPlacement {
    private static let fittedRadius: Float = 12.5
    private static let zoomedPlace = SIMD3<Float>(0, -500, 0)
    private static let zoomedScale: Float = 2.25

    /// The model's origin at a fixed point, its size not corrected by its radius.
    /// See docs/skyrim/ui/item-preview.md#place-by-the-models-own-origin.
    static func originPose(
        of body: ItemPreviewBody, isMagicMenu: Bool, aspectRatio: Float
    ) -> BookModelPlacement.Pose {
        let isWide = aspectRatio > 4.0 / 3
        var (place, base) = inventoryPlace(isWide: isWide)
        if isMagicMenu {
            place = isWide ? SIMD3(26, -500, 6) : SIMD3(34.7, -500, 8)
            base = isWide ? 1.75 : 1.87
        }
        let scale = base * (body.marker?.zoom ?? 1) * screenFactor(aspectRatio: aspectRatio)
        return BookModelPlacement.Pose(
            position: place,
            rotation: body.marker?.orientation ?? InventoryItemPreview.unturned,
            scale: abs(scale)
        )
    }

    private static func inventoryPlace(isWide: Bool) -> (place: SIMD3<Float>, base: Float) {
        isWide ? (SIMD3(-29, -500, 12), 1.5) : (SIMD3(-38, -500, 16), 1.87)
    }

    /// 1 up to 16:9, and less on a wider screen.
    private static func screenFactor(aspectRatio: Float) -> Float {
        min(1, 16 / 9 / aspectRatio)
    }

    /// Where the model's origin stands, with its turn and full scale. `zoom` runs from 0 to 1.
    public static func pose(
        of body: ItemPreviewBody, turn: simd_quatf, zoom: Float, aspectRatio: Float
    ) -> BookModelPlacement.Pose {
        let (place, base) = inventoryPlace(isWide: aspectRatio > 4.0 / 3)
        let fit = body.sphere.radius > 0 ? fittedRadius / body.sphere.radius : 1
        let screen = screenFactor(aspectRatio: aspectRatio)
        let scale = (base + (zoomedScale - base) * zoom) * fit * (body.marker?.zoom ?? 1) * screen
        return BookModelPlacement.Pose(
            position: place + (zoomedPlace - place) * zoom,
            rotation: turn * (body.marker?.orientation ?? InventoryItemPreview.unturned),
            scale: abs(scale)
        ).centred(on: body.sphere.center)
    }

    /// The item's one light; the book adds a second.
    public static var lights: [RenderPointLight] {
        [BookModelPlacement.itemLight]
    }
}
