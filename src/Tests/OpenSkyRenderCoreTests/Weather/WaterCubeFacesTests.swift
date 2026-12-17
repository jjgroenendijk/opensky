// The run-time water cube map's face cameras and refresh order.

import OpenSkyRenderCore
import simd
import Testing

struct WaterCubeFacesTests {
    @Test(arguments: 0 ..< 6)
    func aFaceCentreSeesItsForwardDirection(face: Int) {
        let basis = WaterCubeFaces.basis(face)
        let matrix = WaterCubeFaces.viewProjection(
            face: face, eye: SIMD3(100, 200, 300), near: 1, far: 1000
        )
        let clip = matrix * SIMD4(SIMD3(100, 200, 300) + basis.forward * 10, 1)
        #expect(abs(clip.x / clip.w) < 1e-5)
        #expect(abs(clip.y / clip.w) < 1e-5)
        let right = matrix * SIMD4(SIMD3(100, 200, 300) + (basis.forward + basis.right) * 10, 1)
        #expect(abs(right.x / right.w - 1) < 1e-4)
        let up = matrix * SIMD4(SIMD3(100, 200, 300) + (basis.forward + basis.up) * 10, 1)
        #expect(abs(up.y / up.w - 1) < 1e-4)
    }

    @Test func positiveXFaceFollowsTheCubeLookupAxes() {
        // A lookup along +X with -Z grows to the right of the face's texture.
        let basis = WaterCubeFaces.basis(0)
        #expect(basis.right == SIMD3(0, 0, -1))
        #expect(basis.up == SIMD3(0, 1, 0))
    }

    @Test func refreshDrawsOppositeSlotsAndResortsAfterACycle() {
        var schedule = WaterCubeSchedule()
        #expect(schedule.next(allFaces: false) == [0, 5])
        #expect(schedule.next(allFaces: false) == [1, 4])
        #expect(schedule.next(allFaces: false) == [2, 3])
        #expect(schedule.order == [0, 5, 1, 4, 2, 3])
        #expect(schedule.next(allFaces: false) == [0, 3])
    }

    @Test func theWorldMapDrawsEveryFace() {
        var schedule = WaterCubeSchedule()
        #expect(schedule.next(allFaces: true).sorted() == Array(0 ..< 6))
        #expect(schedule.next(allFaces: false) == [0, 5])
    }
}
