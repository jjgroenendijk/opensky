// The item preview's state: the mesh path it shows, the player's turns, and the zoom.

import Foundation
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

    /// docs/skyrim/ui/item-preview.md#turning: 0.716 degrees a count at the default.
    @Test func aHeldItemTurnsWithTheMouseAndANewOneStartsUnturned() {
        var preview = InventoryItemPreview()
        preview.show("a.nif")
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        #expect(preview.turn == InventoryItemPreview.unturned)
        preview.isHeld = true
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        #expect(abs(preview.turn.angle - 0.25) < 0.0001)
        // The near side, at +Y, moves right with the mouse; right is -X.
        #expect(preview.turn.act(SIMD3(0, 1, 0)).x < 0)
        preview.show("b.nif")
        #expect(preview.turn == InventoryItemPreview.unturned)
        preview.show("torch.nif", isLight: true)
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        #expect(preview.turn == InventoryItemPreview.unturned)
    }

    /// A move up takes the near side, at +Y, up; the invert option flips only the tilt.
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
        #expect(turn.act(SIMD3(0, 1, 0)).z > 0)
        #expect(tilted(inverted: true).act(SIMD3(0, 1, 0)).z < 0)
    }

    /// Only the larger axis acts, the near side at +Y follows, and invert does not count.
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
        #expect(up.act(SIMD3(0, 1, 0)).z > 0)
        #expect(turned(SIMD2(1, 0.4)).act(SIMD3(0, 1, 0)).x < 0)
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

    /// The menu keeps the last 7 models with their turns.
    @Test func aModelComesBackWithItsTurn() {
        var preview = InventoryItemPreview()
        preview.isHeld = true
        preview.show("a.nif")
        preview.drag(right: 10, down: 0, lookSetting: 0.5)
        let turn = preview.turn
        for index in 1 ... 6 {
            preview.show("other\(index).nif")
        }
        preview.show("a.nif")
        #expect(preview.turn == turn)
        preview.show("other7.nif")
        preview.show("a.nif")
        #expect(preview.turn == InventoryItemPreview.unturned)
    }

    /// The zoom is a switch at 1.5 a second each way, and a press while it moves is ignored.
    @Test func theZoomRunsAllTheWayInAndOut() {
        var preview = InventoryItemPreview()
        func tick(_ now: Double) {
            preview.tick(now: now, lookSetting: 0.5, invertsTilt: false)
        }
        #expect(preview.switchZoom() == false, "no model")
        preview.show("a.nif")
        tick(1)
        #expect(preview.switchZoom() == true)
        tick(1.4)
        #expect(abs(preview.zoom - 0.6) < 1e-5)
        #expect(preview.isZooming && !preview.isZoomedIn)
        #expect(preview.switchZoom() == false)
        tick(2)
        #expect(preview.zoom == 1 && preview.isZoomedIn)
        preview.show("b.nif")
        #expect(preview.zoom == 1)
        #expect(preview.switchZoom() == true)
        tick(2.4)
        #expect(abs(preview.zoom - 0.4) < 1e-5)
        tick(3)
        #expect(preview.zoom == 0 && !preview.isZooming)
    }

    @Test func theWheelZoomsInOnlyFromTheRestAndOutOnlyFromTheEnd() {
        var preview = InventoryItemPreview()
        preview.show("a.nif")
        preview.tick(now: 1, lookSetting: 0.5, invertsTilt: false)
        #expect(preview.zoom(wheelStep: -1) == false)
        #expect(preview.zoom(wheelStep: 0) == false)
        #expect(preview.zoom(wheelStep: 1) == true)
        preview.tick(now: 2, lookSetting: 0.5, invertsTilt: false)
        #expect(preview.zoom(wheelStep: 1) == false)
        #expect(preview.zoom(wheelStep: -1) == true)
        preview.show("torch.nif", isLight: true)
        preview.tick(now: 3, lookSetting: 0.5, invertsTilt: false)
        #expect(preview.switchZoom() == false, "a light item")
    }
}
