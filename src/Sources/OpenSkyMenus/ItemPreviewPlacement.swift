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

nonisolated public enum ItemPreviewPlacement {
    private static let fittedRadius: Float = 12.5
    private static let zoomedPlace = SIMD3<Float>(0, -500, 0)
    private static let zoomedScale: Float = 2.25

    /// Where the model's origin stands, with its turn and full scale. `zoom` runs from 0 to 1.
    public static func pose(
        of body: ItemPreviewBody, turn: simd_quatf, zoom: Float, aspectRatio: Float
    ) -> BookModelPlacement.Pose {
        let isWide = aspectRatio > 4.0 / 3
        let place: SIMD3<Float> = isWide ? SIMD3(-29, -500, 12) : SIMD3(-38, -500, 16)
        let base: Float = isWide ? 1.5 : 1.87
        let fit = body.sphere.radius > 0 ? fittedRadius / body.sphere.radius : 1
        let screen = min(1, 16 / 9 / aspectRatio)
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
