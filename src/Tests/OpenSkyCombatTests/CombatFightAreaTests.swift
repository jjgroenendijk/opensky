// The area every fighter has round the place its fight began.
// Rules: docs/skyrim/combat/combat-area.md.

@testable import OpenSkyCombat
import simd
import Testing

@MainActor
struct CombatFightAreaTests {
    private func step(_ area: inout CombatFightArea, at feet: SIMD3<Float>, faced: Bool = false) {
        area.advance(by: 1, feet: feet, targetHeight: 300, facesIt: { faced })
    }

    @Test func theFirstHitMakesTheAreaLargerAndMovesIt() {
        var area = CombatFightArea(centre: .zero)
        area.note(health: 1)
        step(&area, at: SIMD3(1000, 0, 0))
        #expect(area.sphere == CombatSphere(centre: .zero, radius: 4096))
        area.note(health: 0.9)
        step(&area, at: SIMD3(1000, 0, 0))
        #expect(area.sphere == CombatSphere(centre: SIMD3(1000, 0, 0), radius: 8192))
        step(&area, at: SIMD3(2000, 0, 0))
        #expect(area.centre.x == 1000)
        for _ in 0 ..< 999 {
            step(&area, at: .zero)
        }
        #expect(area.sphere.radius == 4096)
    }

    @Test func aTargetThatFacesTheFighterMovesTheArea() {
        var area = CombatFightArea(centre: .zero)
        step(&area, at: SIMD3(700, 0, 0), faced: true)
        #expect(area.centre.x == 700)
        let limit = CombatFightArea.facingLimit
        #expect(CombatFightArea.faces(angle: 0, distance: 4124, radii: 28))
        #expect(!CombatFightArea.faces(angle: 0, distance: 4125, radii: 28))
        #expect(CombatFightArea.faces(angle: -limit, distance: 1024, radii: 0))
        #expect(!CombatFightArea.faces(angle: limit, distance: 1025, radii: 0))
        #expect(!CombatFightArea.faces(angle: limit * 1.01, distance: 1, radii: 0))
    }

    @Test func aFlyerHasTwiceTheRadiusAtTheHeightOfItsTarget() {
        var area = CombatFightArea(centre: .zero)
        area.flies = true
        step(&area, at: .zero)
        #expect(area.sphere == CombatSphere(centre: SIMD3(0, 0, 300), radius: 8192))
    }

    @Test func aFlightEndsWithANewAreaWhereTheFighterStands() {
        var area = CombatFightArea(centre: .zero)
        area.setActive(false, feet: SIMD3(500, 0, 0))
        #expect(area.centre == .zero)
        area.setActive(true, feet: SIMD3(900, 0, 0))
        #expect(area.centre.x == 900)
    }

    @Test func aGoalOutsideIsPulledToTheEdge() {
        let sphere = CombatSphere(centre: .zero, radius: 100)
        #expect(sphere.pulled(SIMD3(50, 0, 0), from: .zero) == SIMD3(50, 0, 0))
        #expect(sphere.pulled(SIMD3(200, 0, 0), from: .zero) == SIMD3(100, 0, 0))
        let start = SIMD3<Float>(0, 300, 0)
        #expect(sphere.pulled(SIMD3(300, 300, 0), from: start) == start)
    }
}
