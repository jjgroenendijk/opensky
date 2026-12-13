// The membrane fill colour keys, the holes reference, and what one frame draws.

@testable import OpenSkyRendering
import simd
import Testing

struct MembraneLookTests {
    private func look() -> MembraneLook {
        var look = MembraneLook(fillColor: SIMD3(1, 0, 0))
        look.fillKeys = [
            MembraneColorKey(color: SIMD3(1, 0, 0), scale: 1, time: 1),
            MembraneColorKey(color: SIMD3(0, 0, 1), scale: 3, time: 3)
        ]
        return look
    }

    @Test func theFillKeyIsClampedToTheKeyTimesAndBlendsBetweenThem() {
        let look = look()
        #expect(look.fillKey(at: 0).color == SIMD3(1, 0, 0))
        #expect(look.fillKey(at: 2).color == SIMD3(0.5, 0, 0.5))
        #expect(look.fillKey(at: 2).scale == 2)
        #expect(look.fillKey(at: 9).color == SIMD3(0, 0, 1))
    }

    @Test func aLookWithoutKeysKeepsItsFillColour() {
        let look = MembraneLook(fillColor: SIMD3(0, 1, 0))
        #expect(look.fillKey(at: 5).color == SIMD3(0, 1, 0))
        #expect(look.fillKey(at: 5).scale == 1)
    }

    @Test func theHolesReferenceBlendsAndClamps() {
        var holes = MembraneHoles()
        holes.startTime = 1
        holes.endTime = 3
        holes.startValue = 0
        holes.endValue = 300
        #expect(holes.reference(at: 0) == 0)
        #expect(holes.reference(at: 2) == 150)
        #expect(holes.reference(at: 5) == 255)
        holes.endTime = 1
        holes.startValue = 40
        #expect(holes.reference(at: 9) == 40)
    }

    @Test func aDrawScrollsTheFillAndReadsThePaletteRowFromTheRed() {
        var look = look()
        look.fillScroll = SIMD2(0.75, -0.25)
        let draw = look.draw(on: .player, at: 2)
        #expect(draw.uvOffset == SIMD2(0.5, 0.5))
        #expect(draw.colorScale == 2)
        #expect(abs(draw.paletteRow - pow(0.5, 1 / 2.2)) < 1e-5)
    }
}
