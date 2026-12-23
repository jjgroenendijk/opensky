// PIDN, MRKS, FOGS, PMRK, SUMM, and THMB: the player's identity, the map markers, the
// local map fog, the custom marker, and the save list row come back as they were.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
import OpenSkySaveInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct MenuStateSaveTests {
    private static let identity = PlayerIdentityState(
        race: FormID(0x13748), isFemale: true, name: "Ada",
        face: PlayerFace(
            morphs: [0.25, -0.5], parts: [2, -1], headParts: [FormID(0x1234)],
            hairColor: FormID(0x5678),
            tints: [PlayerTintLayer(maskIndex: 3, color: SIMD4(10, 20, 30, 255), strength: 0.5)],
            weight: 75, height: 1.03, faceTexture: FormID(0x9ABC)
        )
    )
    private static let marker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_6E2A)

    @Test func identityMarkersAndFogSurviveAnEncodeAndDecode() throws {
        var fog = LocalMapFogState()
        if case let .exterior(cell) = OpenSkySaveFixture.riverwood {
            fog.reveal(
                LocalMapFogUnit(cell: .exterior(cell)),
                around: SIMD2(Float(cell.x), Float(cell.y)) * 4096 + 900
            )
            fog.fullySeen.insert(CellCoordinate(x: cell.x + 1, y: cell.y))
        }
        fog.reveal(
            LocalMapFogUnit(cell: .interior(FormID(0x138C)), block: SIMD2(-2, 3)),
            around: SIMD2(-6000, 14000)
        )
        let markerState = MapMarkerState(isVisible: true, isDiscovered: false, canTravelTo: true)
        let custom = PlayerSetMapMarker(worldspace: "Tamriel", position: SIMD3(1024, -2048.5, 0))
        let outside = LastExteriorPlace(worldspace: "WhiterunWorld", position: SIMD3(20, -30, 5))
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: .player, cell: nil, components: [
                        Self.identity.erased,
                        fog.erased,
                        custom.erased,
                        outside.erased
                    ]
                ),
                OpenSkySaveFixture.entry(
                    key: Self.marker, cell: nil, components: [markerState.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        for tag in ["PIDN", "PCPX", "MRKS", "FOGS", "PMRK", "PEXT"] {
            #expect(data.range(of: Data(tag.utf8)) != nil, "\(tag) written")
        }
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        let store = WorldStateStore()
        store.restore(from: file.snapshot)
        #expect(store.component(PlayerIdentityState.self, for: .player) == Self.identity)
        #expect(store.component(LocalMapFogState.self, for: .player) == fog)
        #expect(store.component(PlayerSetMapMarker.self, for: .player) == custom)
        #expect(store.component(LastExteriorPlace.self, for: .player) == outside)
        #expect(store.component(MapMarkerState.self, for: Self.marker) == markerState)
    }

    /// An indoor row is the shortest one, so a list of only these must pass the count check.
    @Test func aMapOfOnlyIndoorBlocksLoads() throws {
        var fog = LocalMapFogState()
        for block in 0 ..< 5 {
            let unit = LocalMapFogUnit(
                cell: .interior(FormID(0x138C)),
                block: SIMD2(Int8(block), 0)
            )
            fog.squares[unit] = SIMD4(1, 2, 3, 4)
        }
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: .player, cell: nil, components: [fog.erased])],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot == original)
    }

    @Test func summaryAndThumbnailAreReadWithoutTheWorld() throws {
        let summary = SaveSummary(
            characterName: "Ada", level: 3, raceName: "Redguard", locationName: "Riverwood",
            playSeconds: 125
        )
        let pixels = Data(repeating: 7, count: 8)
        let thumbnail = try #require(SaveThumbnail(width: 2, height: 1, rgba: pixels))
        let data = OpenSkySaveEncoder.encode(
            snapshot: OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood),
            fingerprint: OpenSkySaveFixture.fingerprint,
            metadata: OpenSkySaveFixture.metadata,
            summary: summary,
            thumbnail: thumbnail
        )
        let read = try OpenSkySaveSummaryCodec.readSummary(data)
        #expect(read.summary == summary)
        #expect(read.thumbnail == thumbnail)
        #expect(read.metadata == OpenSkySaveFixture.metadata)
        _ = try OpenSkySaveDecoder.decode(data)
    }

    @Test func aThumbnailThatDoesNotFillItsSizeIsRefused() {
        #expect(SaveThumbnail(width: 2, height: 2, rgba: Data(count: 8)) == nil)
        #expect(SaveThumbnail(width: 0, height: 1, rgba: Data()) == nil)
    }
}
