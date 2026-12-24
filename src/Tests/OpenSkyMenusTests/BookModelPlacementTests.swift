// The book scene: its narrow camera, where the open book rests, how it turns and leans,
// how it glides, and its two lights.

import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import simd
import Testing

struct BookModelPlacementTests {
    private func near(_ lhs: Float, _ rhs: Float, _ tolerance: Float = 0.01) -> Bool {
        abs(lhs - rhs) < tolerance
    }

    private func clip(_ point: SIMD3<Float>, _ camera: BookModelCamera) -> SIMD3<Float> {
        let clip = camera.viewProjection * SIMD4(point, 1)
        return SIMD3(clip.x, clip.y, clip.z) / clip.w
    }

    /// At 16:9 a point 110 × 16 / 9 ahead and 17.53 up sits on the top edge: the view is
    /// 35.07 high at the book's distance, at every screen shape.
    @Test func theCameraIsNarrowAndLooksAlongMinusY() {
        let camera = BookModelPlacement.camera(aspectRatio: 16 / 9)
        let distance: Float = 110 * 16 / 9
        #expect(near(clip(SIMD3(0, -distance, 17.53), camera).y, 1))
        #expect(near(clip(SIMD3(-17.53 * 16 / 9, -distance, 0), camera).x, 1))
        let depth = clip(SIMD3(0, -distance, 0), camera).z
        #expect(depth > 0 && depth < 1)
    }

    /// The book rests on the ray through (0.5, 0.445) of the screen: 195.6 out at 16:9.
    @Test func theBookRestsOnTheRayAtTheDistanceTimesTheShape() {
        let placed = BookModelPlacement.placed(
            isNote: false, inventoryTurn: nil, aspectRatio: 16 / 9
        )
        #expect(near(simd_length(placed.position), 195.56))
        #expect(near(placed.position.x, 0))
        #expect(near(placed.position.z, 1.93, 0.05))
        let note = BookModelPlacement.placed(isNote: true, inventoryTurn: nil, aspectRatio: 16 / 9)
        #expect(near(simd_length(note.position), 160))
    }

    /// The vanilla marker (1.570, 0, 3.141) with the lean: the pages face the eye and
    /// tip 25 degrees up; the top edge leans away.
    @Test func theMarkerTurnAndTheLeanFaceThePagesToTheEye() {
        let placed = BookModelPlacement.placed(
            isNote: false, inventoryTurn: SIMD3(1.570, 0, 3.141), aspectRatio: 16 / 9
        )
        let pages = simd_act(placed.rotation, SIMD3<Float>(0, 0, 1))
        let top = simd_act(placed.rotation, SIMD3<Float>(0, 1, 0))
        let side = simd_act(placed.rotation, SIMD3<Float>(1, 0, 0))
        #expect(near(pages.y, 0.906) && near(pages.z, 0.423))
        #expect(near(top.y, -0.423) && near(top.z, 0.906))
        #expect(near(side.x, -1))
    }

    @Test func aModelWithoutAMarkerHasAFixedTurnAndNoLean() {
        let placed = BookModelPlacement.placed(isNote: false, inventoryTurn: nil, aspectRatio: 1)
        let pages = simd_act(placed.rotation, SIMD3<Float>(0, 0, 1))
        #expect(near(pages.y, 1))
    }

    /// Centring moves the box centre onto the rest point.
    @Test func centringPutsTheBoxCentreOnThePoint() {
        let placed = BookModelPlacement.placed(
            isNote: false, inventoryTurn: SIMD3(1.570, 0, 3.141), aspectRatio: 16 / 9
        )
        let centre = SIMD3<Float>(1, 2, 3)
        let moved = placed.centred(on: centre).matrix * SIMD4(centre, 1)
        #expect(simd_length(SIMD3(moved.x, moved.y, moved.z) - placed.position) < 0.01)
    }

    @Test func theGlideStartsFarAboveAndEasesIn() {
        let start = BookModelPlacement.pose(startingAt: .unplaced)
        #expect(start.position == SIMD3(-23, -501, 60))
        let placed = BookModelPlacement.placed(isNote: false, inventoryTurn: nil, aspectRatio: 1)
        #expect(BookModelPlacement.ease(0.25) > 0.14 && BookModelPlacement.ease(0.25) < 0.15)
        let half = BookModelPlacement.blend(start, placed, eased: 0.5)
        #expect(half.position == (start.position + placed.position) / 2)
        let end = BookModelPlacement.blend(start, placed, eased: 1)
        #expect(simd_length(end.position - placed.position) < 0.001)
        #expect(abs(simd_dot(end.rotation.vector, placed.rotation.vector)) > 0.9999)
    }

    /// docs/skyrim/ui/books.md: a book read in the world starts with its own turn and scale.
    @Test func aPlacedBookStartsWithItsOwnTurnAndScale() {
        let start = BookModelPlacement.pose(
            startingAt: .placed(rotation: SIMD3(0, 0, .pi / 2), scale: 1.5)
        )
        #expect(start.position == SIMD3(-23, -501, 60))
        #expect(start.scale == 1.5)
        // A quarter turn clockwise from above takes north to east.
        #expect(simd_distance(start.rotation.act(SIMD3(0, 1, 0)), SIMD3(1, 0, 0)) < 0.0001)
        let flat = BookModelPlacement.pose(startingAt: .unplaced)
        #expect(flat.rotation.act(SIMD3(0, 1, 0)) == SIMD3(0, 1, 0))
        #expect(flat.scale == 1)
    }

    @Test func aBookFromAMenuStartsWhereThePreviewStood() {
        let turn = simd_quatf(angle: 1, axis: SIMD3(0, 0, 1))
        let start = BookModelPlacement.pose(
            startingAt: .preview(origin: SIMD3(-29, -500, 12), turn: turn, scale: 0.7)
        )
        #expect(start == .init(position: SIMD3(-29, -500, 12), rotation: turn, scale: 0.7))
        let none = BookModelPlacement.pose(startingAt: .noPreview)
        #expect(none.position == .zero && none.scale == 1)
    }

    @Test func theTwoLightsStandAtFixedPointsOfTheScene() {
        let lights = BookModelPlacement.lights
        #expect(lights.map(\.position) == [SIMD3(100, -350, 100), SIMD3(10, -75, 10)])
        #expect(near(lights[0].color.x, 0.98 * 1.75))
        #expect(lights.allSatisfy { $0.radius == 400 })
    }
}
