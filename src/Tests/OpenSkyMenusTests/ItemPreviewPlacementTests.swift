// Where the previewed item stands and how big it is. See docs/skyrim/ui/item-preview.md.

import OpenSkyFormatsCore
import OpenSkyFormatsMesh
@testable import OpenSkyMenus
import OpenSkyRendering
import simd
import Testing

struct ItemPreviewPlacementTests {
    private static let wide: Float = 16.0 / 9
    private static let sphere = BoundingSphere(center: SIMD3(1, 2, 3), radius: 25)

    private static func pose(
        _ body: ItemPreviewBody, zoom: Float = 0, aspectRatio: Float = wide
    ) -> BookModelPlacement.Pose {
        ItemPreviewPlacement.pose(
            of: body, turn: InventoryItemPreview.unturned, zoom: zoom, aspectRatio: aspectRatio
        )
    }

    /// Where the sphere's centre lands.
    private static func place(_ pose: BookModelPlacement.Pose) -> SIMD3<Float> {
        let point = pose.matrix * SIMD4(sphere.center, 1)
        return SIMD3(point.x, point.y, point.z)
    }

    @Test func theCentreStandsAtTheScreensPoint() {
        let body = ItemPreviewBody(sphere: Self.sphere)
        let wide = Self.pose(body)
        #expect(simd_distance(Self.place(wide), SIMD3(-29, -500, 12)) < 1e-3)
        #expect(abs(wide.scale - 0.75) < 1e-6)
        let narrow = Self.pose(body, aspectRatio: 4.0 / 3)
        #expect(simd_distance(Self.place(narrow), SIMD3(-38, -500, 16)) < 1e-3)
        #expect(abs(narrow.scale - 0.935) < 1e-6)
        #expect(abs(Self.pose(body, aspectRatio: 32.0 / 9).scale - 0.375) < 1e-6)
    }

    @Test func theZoomGoesInAStraightLineAndKeepsTheOtherFactors() {
        let marker = NIFInventoryMarker(rotation: .zero, zoom: -2)
        let body = ItemPreviewBody(sphere: Self.sphere, marker: marker)
        let half = Self.pose(body, zoom: 0.5)
        #expect(simd_distance(Self.place(half), SIMD3(-14.5, -500, 6)) < 1e-3)
        #expect(abs(half.scale - 1.875) < 1e-6)
        let full = Self.pose(body, zoom: 1)
        #expect(simd_distance(Self.place(full), SIMD3(0, -500, 0)) < 1e-3)
        #expect(abs(full.scale - 2.25) < 1e-6)
    }

    /// docs/skyrim/ui/item-preview.md#place-by-the-models-own-origin
    @Test func theOriginStandsAtTheScreensPoint() {
        func expect(
            _ isMagicMenu: Bool, _ aspectRatio: Float, place: SIMD3<Float>, scale: Float
        ) {
            let marker = NIFInventoryMarker(rotation: .zero, zoom: -2)
            let pose = ItemPreviewPlacement.originPose(
                of: ItemPreviewBody(sphere: Self.sphere, marker: marker),
                isMagicMenu: isMagicMenu, aspectRatio: aspectRatio
            )
            #expect(pose.position == place)
            #expect(abs(pose.scale - scale) < 1e-5)
        }
        expect(true, Self.wide, place: SIMD3(26, -500, 6), scale: 3.5)
        expect(true, 4 / 3, place: SIMD3(34.7, -500, 8), scale: 3.74)
        expect(true, 32 / 9, place: SIMD3(26, -500, 6), scale: 1.75)
        expect(false, Self.wide, place: SIMD3(-29, -500, 12), scale: 3)
        expect(false, 4 / 3, place: SIMD3(-38, -500, 16), scale: 3.74)
    }

    @Test func aModelWithoutARadiusKeepsTheBaseScale() {
        let body = ItemPreviewBody(sphere: BoundingSphere(center: .zero, radius: 0))
        #expect(Self.pose(body).scale == 1.5)
    }

    /// The marker turns the model first, then the player's turn goes about the view's axes.
    @Test func theMarkerTurnsTheModelBeforeThePlayer() {
        let marker = NIFInventoryMarker(rotation: SIMD3(.pi / 2, 0, 0), zoom: 1)
        let pose = ItemPreviewPlacement.pose(
            of: ItemPreviewBody(sphere: Self.sphere, marker: marker),
            turn: simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)), zoom: 0,
            aspectRatio: Self.wide
        )
        #expect(simd_distance(pose.rotation.act(SIMD3(0, 0, 1)), SIMD3(-1, 0, 0)) < 1e-5)
    }
}
