// The inventory preview's state: the mesh path it shows, the turns by the mouse, and
// the placement that centres and fits a model.

import Foundation
import OpenSkyFormatsMesh
@testable import OpenSkyMenus
import simd
import Testing

struct InventoryItemPreviewTests {
    @Test func aRecordPathGainsTheMeshesFolder() {
        var preview = InventoryItemPreview()
        preview.show("Weapons\\Iron\\LongSword.nif")
        #expect(preview.modelPath == "meshes\\weapons\\iron\\longsword.nif")
        preview.show("meshes\\clutter\\bucket.nif")
        #expect(preview.modelPath == "meshes\\clutter\\bucket.nif")
        preview.show(nil)
        #expect(preview.modelPath == nil)
    }

    /// docs/skyrim/ui/inventory-menu.md#turning: 0.716 degrees a count at the default.
    @Test func aHeldItemTurnsWithTheMouseAndANewOneStartsUnturned() {
        var preview = InventoryItemPreview()
        preview.show("a.nif")
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        #expect(preview.turn == InventoryItemPreview.unturned)
        preview.isHeld = true
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        #expect(abs(preview.turn.angle - 0.25) < 0.0001)
        // The near side, at -Y, moves right with the mouse.
        #expect(preview.turn.act(SIMD3(0, -1, 0)).x > 0)
        preview.show("b.nif")
        #expect(preview.turn == InventoryItemPreview.unturned)
        preview.show("torch.nif", isLight: true)
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        #expect(preview.turn == InventoryItemPreview.unturned)
    }

    /// A move up takes the near side, at -Y, up; the invert option flips only the tilt.
    @Test func anUpwardMoveTiltsWithTheFrameTime() {
        func tilted(inverted: Bool) -> simd_quatf {
            var preview = InventoryItemPreview()
            preview.show("a.nif")
            preview.isHeld = true
            preview.tick(now: 1, lookSetting: 0.5, invertsTilt: inverted)
            preview.drag(right: 0, down: -10, lookSetting: 0.5)
            preview.tick(now: 1.1, lookSetting: 0.5, invertsTilt: inverted)
            return preview.turn
        }
        let turn = tilted(inverted: false)
        #expect(abs(turn.angle - 10 * 50 * 0.1 * 0.0125 * 0.85) < 0.0001)
        #expect(turn.act(SIMD3(0, -1, 0)).z > 0)
        #expect(tilted(inverted: true).act(SIMD3(0, -1, 0)).z < 0)
    }

    /// Only the larger axis acts, the near side at -Y follows, and invert does not count.
    @Test func theStickTurnsTheItemWithoutAButton() {
        func turned(_ stick: SIMD2<Float>, isLight: Bool = false) -> simd_quatf {
            var preview = InventoryItemPreview()
            preview.show("a.nif", isLight: isLight)
            preview.tick(now: 1, lookSetting: 0.5, invertsTilt: true)
            preview.tilt(stick: stick)
            preview.tick(now: 1.1, lookSetting: 0.5, invertsTilt: true)
            preview.tick(now: 1.2, lookSetting: 0.5, invertsTilt: true)
            return preview.turn
        }
        let up = turned(SIMD2(0.4, 1))
        #expect(abs(up.angle - 0.3) < 0.0001)
        #expect(up.act(SIMD3(0, -1, 0)).z > 0)
        #expect(turned(SIMD2(1, 0.4)).act(SIMD3(0, -1, 0)).x > 0)
        #expect(turned(SIMD2(1, 0), isLight: true) == InventoryItemPreview.unturned)
    }

    /// The movie hears of each turn that was carried out, and of none that was refused.
    @MainActor @Test func eachTurnReachesTheMovie() throws {
        var preview = InventoryItemPreview()
        preview.isHeld = true
        preview.drag(right: 1, down: 0, lookSetting: 0.5)
        #expect(preview.takeTurns() == 0, "no model")
        preview.show("a.nif")
        preview.drag(right: 1, down: 0, lookSetting: 0.5)
        preview.drag(right: 0, down: 2, lookSetting: 0.5)
        preview.tilt(stick: SIMD2(1, 0))
        preview.tick(now: 1, lookSetting: 0.5, invertsTilt: false)
        let turns = preview.takeTurns()
        #expect(turns == 3)
        #expect(preview.takeTurns() == 0)

        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: ["ItemRotating"])
        InventoryMenuMovieBridge.itemRotated(turns: turns, runtime: runtime)
        #expect(log.names == ["ItemRotating", "ItemRotating", "ItemRotating"])
        #expect(log.arguments(of: "ItemRotating")?.isEmpty == true)
    }

    @Test func thePlacementCentresAndFitsTheBounds() {
        let placement = InventoryItemPreview.placement(
            bounds: (min: SIMD3(10, 10, 10), max: SIMD3(14, 10, 10)),
            turn: InventoryItemPreview.unturned
        )
        let middle = placement * SIMD4<Float>(12, 10, 10, 1)
        let end = placement * SIMD4<Float>(14, 10, 10, 1)
        #expect(simd_distance(SIMD3(middle.x, middle.y, middle.z), InventoryItemPreview.centre)
            < 0.0001)
        #expect(abs(simd_distance(middle, end) - InventoryItemPreview.radius) < 0.0001)
    }

    /// The marker turns the model before the fit, and its zoom scales the fit.
    @Test func theInventoryMarkerTurnsAndZoomsTheModel() {
        let marker = NIFInventoryMarker(rotation: SIMD3(0, 0, .pi / 2), zoom: 2)
        let placement = InventoryItemPreview.placement(
            bounds: (min: SIMD3(-2, 0, 0), max: SIMD3(2, 0, 0)),
            turn: InventoryItemPreview.unturned, marker: marker
        )
        let centre = placement * SIMD4<Float>(0, 0, 0, 1)
        let tip = placement * SIMD4<Float>(0, 2, 0, 1)
        #expect(abs(simd_distance(centre, tip) - 2 * InventoryItemPreview.radius) < 0.0001)
        let turned = marker.orientation.act(SIMD3(0, 2, 0))
        #expect(simd_distance(turned, SIMD3(2, 0, 0)) < 0.0001)
    }
}
