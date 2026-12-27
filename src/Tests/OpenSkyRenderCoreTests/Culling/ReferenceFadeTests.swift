// Distance fades of placed references by category and size.

import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
import Testing

struct ReferenceFadeTests {
    let fades = ReferenceFadeDistances(actors: 10, items: 5, objects: 15)
    let lower = SIMD3<Float>(-64, -64, -64)
    let upper = SIMD3<Float>(64, 64, 64)

    @Test
    func bandFollowsTheBoundRadius() throws {
        let band = try #require(fades.band(.object, radius: 100))
        // End 1000, start 600: fade from 720, gone at 880, times 15.
        #expect(abs(band.lowerBound - 15 * 720) < 0.01)
        #expect(abs(band.upperBound - 15 * 880) < 0.01)
        #expect(fades.band(.none, radius: 100) == nil)
        #expect(fades.band(.distant, radius: 100) == 108_000 ... 132_000)
    }

    @Test
    func smallReferenceKeepsTheMinimumStart() throws {
        let band = try #require(fades.band(.item, radius: 10))
        // Start 500, end 1000: fade from 650, gone at 850, times 5.
        #expect(abs(band.lowerBound - 5 * 650) < 0.01)
        #expect(abs(band.upperBound - 5 * 850) < 0.01)
    }

    @Test
    func hugeReferenceStopsAtTheLoadedGrid() throws {
        let band = try #require(fades.band(.object, radius: 4096))
        let end = fades.gridReach - 4096
        let start = 0.6 * end
        #expect(abs(band.upperBound - 15 * (start + 0.7 * (end - start))) < 0.1)
    }

    @Test
    func theLoadedGridSetsTheReach() {
        #expect(fades.gridReach == 2048 * 4)
        let wide = ReferenceFadeDistances(actors: 10, items: 5, objects: 15, gridsToLoad: 7)
        #expect(wide.gridReach == 2048 * 6)
        let unset = ReferenceFadeDistances(actors: 10, items: 5, objects: 15, gridsToLoad: .nan)
        #expect(unset.gridReach == fades.gridReach)
    }

    /// The refraction of an actor fades from 180 to 216 units for each unit of the actor fade.
    @Test
    func aRefractedActorFadesByTheActorDistance() {
        let near = ReferenceFadeDistances(actors: 6, items: 0, objects: 0)
        #expect(near.actorRefractionFade(distance: 1000, cameraFactor: 1) == 1)
        #expect(abs(near.actorRefractionFade(distance: 1188, cameraFactor: 1) - 0.5) < 1e-3)
        #expect(abs(near.actorRefractionFade(distance: 594, cameraFactor: 2) - 0.5) < 1e-3)
        #expect(near.actorRefractionFade(distance: 1300, cameraFactor: 1) == 0)
        let off = ReferenceFadeDistances.off
        #expect(abs(off.actorRefractionFade(distance: 990, cameraFactor: 3) - 0.5) < 1e-3)
    }

    /// At a multiplier of 5 a decal shape is gone 18,000 units away, and whole at 16,200.
    @Test
    func aDecalShapeFadesByItsOwnDistance() {
        let normal = ReferenceFadeDistances(actors: 6, items: 3, objects: 5)
        func lost(_ distance: Float, _ category: ReferenceFadeCategory = .object) -> Float {
            ReferenceFadeDistances.decalFade(detail: normal.surfaceDetail(
                category, bounds: ReferenceFadeBounds(
                    lower: lower, upper: upper, viewer: SIMD3(distance, 0, 0)
                )
            ))
        }
        #expect(lost(16000) == 0)
        #expect(abs(lost(17100) - 0.5) < 1e-3)
        #expect(lost(18100) == 1)
        #expect(lost(11000, .item) == 1)
        #expect(lost(50000, .none) == 0)
    }

    /// An actor with a multiplier of 6 keeps its highlight to 3888 units, has half of it at
    /// 4104, and none from 4320. A wider view fades it nearer.
    @Test
    func aHighlightFadesByTheMultiplierOfItsKind() {
        func lost(
            _ distance: Float, _ category: ReferenceFadeCategory, fades: ReferenceFadeDistances,
            cameraFactor: Float = 1
        ) -> Float {
            ReferenceFadeDistances.highlightFade(detail: fades.surfaceDetail(
                category, bounds: ReferenceFadeBounds(
                    lower: lower, upper: upper, viewer: SIMD3(distance, 0, 0),
                    cameraFactor: cameraFactor
                )
            ))
        }
        let normal = ReferenceFadeDistances(actors: 6, items: 3, objects: 9)
        #expect(lost(3880, .actor, fades: normal) == 0)
        #expect(abs(lost(4104, .actor, fades: normal) - 0.5) < 1e-3)
        #expect(lost(4330, .actor, fades: normal) == 1)
        #expect(lost(4104, .actor, fades: normal, cameraFactor: 1.25) == 1)
        let ultra = ReferenceFadeDistances(actors: 15, items: 10, objects: 30)
        #expect(lost(4104, .actor, fades: ultra) == 0)
        // A tree goes by the object multiplier, and flag 0x8000 by 0.2 whatever the options.
        #expect(abs(lost(6156, .tree, fades: normal) - 0.5) < 1e-3)
        #expect(abs(lost(3420, .visibleWhenDistant, fades: ultra) - 0.5) < 1e-3)
        #expect(lost(50000, .none, fades: normal) == 0)
        #expect(normal.band(.tree, radius: 100) == nil)
        #expect(normal.band(.visibleWhenDistant, radius: 100) == nil)
    }

    /// A wider view fades nearer: the distance is multiplied by the camera factor.
    @Test
    func theFieldOfViewScalesTheDistance() {
        let normal = FirstPersonCamera.defaultFOVYRadians
        #expect(abs(ReferenceFadeDistances.cameraFactor(fovYRadians: normal) - 1) < 1e-5)
        let zoomed = FieldOfView.vertical(number: 50)
        #expect(abs(ReferenceFadeDistances.cameraFactor(fovYRadians: zoomed) - 0.625) < 1e-5)
        #expect(ReferenceFadeDistances.cameraFactor(fovYRadians: .nan) == 1)
        // At 5 a tree 1800 units away has a level of detail of 0.05.
        let objects = ReferenceFadeDistances(actors: 0, items: 0, objects: 5)
        #expect(abs(objects.objectDetailPerUnit(cameraFactor: 1) * 1800 - 0.05) < 1.0e-6)
        #expect(abs(objects.objectDetailPerUnit(cameraFactor: 1.25) * 1440 - 0.05) < 1.0e-6)
        #expect(abs(ReferenceFadeDistances.off.objectDetailPerUnit(cameraFactor: 3) * 1800 - 0.05)
            < 1.0e-6)
        let bounds = ReferenceFadeBounds(
            lower: lower, upper: upper, viewer: SIMD3(1000, 0, 0), cameraFactor: 0.5
        )
        #expect(bounds.distance == 500)
    }

    /// Steps the fade in frames of 1/20 s, each stepped on the frame before.
    private func step(
        _ state: ReferenceFadeState?, at distance: Float, seconds: Float, framesSince: Int = 1
    ) -> ReferenceFadeState? {
        let bounds = ReferenceFadeBounds(
            lower: lower, upper: upper, viewer: SIMD3(distance, 0, 0)
        )
        var state = state
        let frames = max(Int((seconds * 20).rounded()), 1)
        for frame in 0 ..< frames {
            state = fades.step(
                .actor, bounds: bounds,
                state: state.map { ($0, frame == 0 ? framesSince : 1) },
                seconds: seconds / Float(frames)
            )
        }
        return state
    }

    private var actorBand: ClosedRange<Float> {
        get throws {
            try #require(fades.band(.actor, radius: Float(3).squareRoot() * 64))
        }
    }

    /// A reference without a state shows only inside the near end of its band.
    @Test
    func aFirstSightTakesItsSideAtOnce() throws {
        let band = try actorBand
        let middle = (band.lowerBound + band.upperBound) / 2
        #expect(step(nil, at: 0, seconds: 0)?.dissolve == 0)
        #expect(step(nil, at: middle, seconds: 0)?.isGone == true)
        #expect(step(nil, at: band.upperBound + 1, seconds: 0)?.isGone == true)
    }

    /// A reference not stepped on the frame before jumps to the end of its fade.
    @Test
    func aGapJumpsToTheEndState() throws {
        let band = try actorBand
        let middle = (band.lowerBound + band.upperBound) / 2
        let shown = step(nil, at: 0, seconds: 0)
        #expect(step(shown, at: band.upperBound + 1, seconds: 0.05, framesSince: 2)?
            .isGone == true)
        #expect(step(shown, at: middle, seconds: 0.05, framesSince: 30)?.dissolve == 0)
        let hidden = step(nil, at: band.upperBound + 1, seconds: 0)
        #expect(step(hidden, at: 0, seconds: 0.05, framesSince: 2)?.dissolve == 0)
    }

    @Test
    func oneFrameMovesTheFadeByAtMostATenth() throws {
        let band = try actorBand
        let shown = step(nil, at: 0, seconds: 0)
        let bounds = ReferenceFadeBounds(
            lower: lower, upper: upper, viewer: SIMD3(band.upperBound + 1, 0, 0)
        )
        let slow = fades.step(.actor, bounds: bounds, state: shown.map { ($0, 1) }, seconds: 1)
        #expect(abs((slow?.dissolve ?? 0) - 0.1) < 1e-6)
    }

    @Test
    func passingTheBandFadesOutOverTwoSeconds() throws {
        let band = try actorBand
        var state = step(nil, at: 0, seconds: 0)
        state = step(state, at: band.upperBound + 1, seconds: 1)
        #expect(abs((state?.dissolve ?? 0) - 0.5) < 1e-4)
        state = step(state, at: band.upperBound + 1, seconds: 1.05)
        #expect(state?.isGone == true)
    }

    @Test
    func insideTheBandTheDirectionHolds() throws {
        let band = try actorBand
        let middle = (band.lowerBound + band.upperBound) / 2
        var state = step(nil, at: band.upperBound + 1, seconds: 0)
        state = step(state, at: middle, seconds: 1)
        #expect(state?.isGone == true)
        state = step(state, at: band.lowerBound - 1, seconds: 0.6)
        #expect(abs((state?.dissolve ?? 0) - 0.5) < 0.001)
        state = step(state, at: middle, seconds: 0.6)
        #expect((state?.dissolve ?? 1) < 1e-4)
    }

    @Test
    func zeroMultiplierNeverFades() {
        #expect(ReferenceFadeDistances.off.isOn == false)
        let bounds = ReferenceFadeBounds(lower: lower, upper: upper, viewer: SIMD3(1e6, 0, 0))
        #expect(ReferenceFadeDistances.off.step(
            .object, bounds: bounds, state: nil, seconds: 1
        ) == nil)
    }
}
