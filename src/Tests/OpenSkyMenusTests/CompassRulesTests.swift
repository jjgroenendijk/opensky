// The compass list: its order, its limits, and how size and alpha follow the distance.

import OpenSkyFormatsCore
@testable import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import simd
import Testing

struct CompassRulesTests {
    private func markers(
        _ frame: CompassFrame, locations: [CompassLocation] = [], playerSet: SIMD3<Float>? = nil
    ) -> [HUDCompassMarker] {
        CompassRules.markers(in: frame, locations: locations, playerSet: playerSet)
    }

    @Test func questsComeFirstThenPlacesEnemiesAndThePlayersMarker() {
        let frame = CompassFrame(
            player: .zero,
            quests: [
                CompassQuestPoint(position: [100, 0, 0]),
                CompassQuestPoint(position: [0, 100, 0], isDoor: true)
            ],
            enemies: [[0, -100, 0]]
        )
        let places = [
            CompassLocation(position: [300, 0, 0], isTravelTarget: true, iconType: 2),
            CompassLocation(position: [-200, 0, 0], isTravelTarget: false, iconType: 4)
        ]
        let shown = markers(frame, locations: places, playerSet: [-100, 0, 0])
        #expect(shown.map(\.kind) == [
            .quest, .questDoor, .undiscovered(icon: 4), .location(icon: 2), .enemy, .playerSet
        ])
        #expect(shown[0].headingDegrees == 90)
        #expect(shown[4].headingDegrees == 180)
        #expect(shown[5].headingDegrees == 270)
    }

    @Test func eachKindHasItsOwnLimit() {
        let many = (1 ... 30).map { SIMD3<Float>(Float($0) * 10, 1, 0) }
        let frame = CompassFrame(
            player: .zero, quests: many.map { CompassQuestPoint(position: $0) }, enemies: many
        )
        let places = many.reversed().map { CompassLocation(position: $0, isTravelTarget: true) }
        let shown = markers(frame, locations: places, playerSet: [1, 0, 0])
        #expect(shown.count(where: { $0.kind == .quest }) == 16)
        #expect(shown.count(where: { $0.kind == .location(icon: 0) }) == 15)
        #expect(shown.count(where: { $0.kind == .enemy }) == 16)
        #expect(shown.count == CompassRules.maximumMarkers)
    }

    @Test func sizeAndAlphaFallWithTheSquaredDistanceInThreeDimensions() {
        let frame = CompassFrame(
            player: .zero,
            quests: [
                CompassQuestPoint(position: [1, 0, 0]),
                CompassQuestPoint(position: [1e6, 0, 0])
            ]
        )
        let place = CompassLocation(position: [3000, 0, 4000], isTravelTarget: true)
        let shown = markers(frame, locations: [place])
        #expect(shown[0].scalePercent.rounded() == 150 && shown[0].opacityPercent.rounded() == 100)
        #expect(shown[1].scalePercent == 100 && shown[1].opacityPercent == 90)
        #expect(shown[2].scalePercent == 120 && shown[2].opacityPercent == 85)
    }

    @Test func aPlaceOutOfReachOrStraightAboveIsLeftOut() {
        let places = [
            CompassLocation(position: [20001, 0, 0], isTravelTarget: true),
            CompassLocation(position: [0, 0, 500], isTravelTarget: true)
        ]
        #expect(markers(CompassFrame(player: .zero), locations: places).isEmpty)
    }

    private static let frameSize = SWFRect(xMin: 0, xMax: 1280 * 20, yMin: 0, yMax: 720 * 20)

    /// A camera at the player that looks along +Y with a square field of view per height.
    private func view(aspect: Float = 16 / 9, scale: Float = 1) -> FloatingMarkerRules.View {
        let projection = float4x4(rows: [
            [1 / aspect, 0, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1], [0, 1, 0, 0]
        ])
        return FloatingMarkerRules.View(
            viewProjection: projection, aspect: aspect, frameSize: Self.frameSize,
            movieScale: scale
        )
    }

    @Test func aFloatingMarkerFadesFromOneToTwoThousandUnits() {
        #expect(FloatingMarkerRules.alpha(at: 0) == 100)
        #expect(FloatingMarkerRules.alpha(at: 1000) == 100)
        #expect(FloatingMarkerRules.alpha(at: 1500) == 50)
        #expect(FloatingMarkerRules.alpha(at: 2000) == nil)
    }

    @Test func aFloatingMarkerStandsWhereTheCameraSeesItsPoint() throws {
        let frame = CompassFrame(player: .zero, quests: [
            CompassQuestPoint(position: [0, 500, 0], floating: [0, 500, 0]),
            CompassQuestPoint(position: [0, 500, 0], isDoor: true, floating: [0, 500, 250]),
            CompassQuestPoint(position: [0, -500, 0], floating: [0, -500, 0]),
            CompassQuestPoint(position: [0, 500, 0])
        ])
        let shown = FloatingMarkerRules.markers(in: frame, view: view())
        #expect(shown.map { $0 == nil } == [false, false, true, true])
        let ahead = try #require(shown[0])
        #expect(simd_distance(ahead.stagePoint, [640, 360]) < 0.1)
        let above = try #require(shown[1])
        #expect(simd_distance(above.stagePoint, [640, 180]) < 0.1)
        #expect(above.isDoor)
    }

    /// A wider window leaves bars beside the movie, and the HUD scale draws it larger.
    @Test func theMoviesPlaceInTheWindowCounts() throws {
        let point = SIMD3<Float>(250, 500, 0)
        let wide = try #require(FloatingMarkerRules.stagePoint(of: point, in: view(aspect: 2)))
        #expect(simd_distance(wide, [640 + 180, 360]) < 0.1)
        let large = try #require(FloatingMarkerRules.stagePoint(of: point, in: view(scale: 2)))
        #expect(simd_distance(large, [640 + 90, 360]) < 0.1)
    }
}
