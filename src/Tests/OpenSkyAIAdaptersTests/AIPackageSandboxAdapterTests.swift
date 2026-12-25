// The AI adapter answers a sandbox's offers and a package actor's space.

@testable import OpenSkyAIAdapters
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct AIPackageSandboxAdapterTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let chair = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
    private static let marker = ReferenceKey.plugin(name: "base.esm", objectID: 0x40)
    private static let seatOffer = SandboxOffer.seat(
        furniture: chair, index: 0, animation: 1, isSpecial: false
    )
    private static let markerOffer = SandboxOffer.idleMarker(marker, position: SIMD3(10, 0, 0))

    init() {
        adapter = AIWorldAdapter(game: host)
    }

    private static func request(usesIdleMarkers: Bool) -> SandboxSeatRequest {
        var request = SandboxSeatRequest(
            center: SIMD3(1, 2, 3), radius: 500, height: -50 ... 60,
            sits: true, sleeps: false, usesSpecialFurniture: false
        )
        request.usesIdleMarkers = usesIdleMarkers
        request.markerStep = 90
        return request
    }

    @Test func idleMarkersJoinTheSeatsOnlyWhenTheSandboxAllowsThem() throws {
        host.fakeFurniture.sandboxOffersResult = [Self.seatOffer]
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        idles.sandboxMarkersResult = [Self.markerOffer]

        let seatsOnly = adapter.worlds.packageSandboxOffers(
            for: Self.actor, in: Self.request(usesIdleMarkers: false)
        )
        #expect(seatsOnly == [Self.seatOffer])
        #expect(idles.sandboxMarkersCalls.isEmpty)

        let both = adapter.worlds.packageSandboxOffers(
            for: Self.actor, in: Self.request(usesIdleMarkers: true)
        )
        #expect(both == [Self.seatOffer, Self.markerOffer])
        #expect(idles.sandboxMarkersCalls.map(\.area) == [IdleSearchArea(
            center: SIMD3(1, 2, 3), radius: 500, height: -50 ... 60, minimumStep: 90
        )])
    }

    /// A list that still serves tests its markers without the height.
    @Test func aRetestReachesTheIdleMarkers() throws {
        host.fakeFurniture.sandboxOffersResult = []
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        idles.sandboxMarkersResult = []
        var request = Self.request(usesIdleMarkers: true)
        request.isRetest = true
        _ = adapter.worlds.packageSandboxOffers(for: Self.actor, in: request)
        #expect(idles.sandboxMarkersCalls.map(\.area.isRetest) == [true])
    }

    @Test func aPackageActorsEnergyComesFromItsRecord() {
        #expect(adapter.worlds.packageActorEnergy(Self.actor) == nil)
        host.fakeActorWorld.actorValueHolderResult = .player
        let runtime = FakeActorValueRuntimePort()
        runtime.valueResult = 12
        runtime.baselineResult = ActorValueBaseline(
            maximums: ActorValues(repeating: 0),
            regenPercentPerSecond: ActorValues(repeating: 0),
            general: [2: 72]
        )
        host.fakeActorValues.runtime = runtime
        #expect(adapter.worlds.packageActorEnergy(Self.actor) == 72)
        #expect(runtime.valueCalls.isEmpty)
    }

    @Test func aPackageActorStandsInItsInterior() {
        #expect(adapter.worlds.packageActorSpace(Self.actor) == nil)
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x40))
        #expect(adapter.worlds.packageActorSpace(Self.actor) == .interior(FormID(0x40)))
    }

    /// No cell's references hold the player.
    @Test func thePlayerStandsInTheLoadedInteriorOrTheWorldspace() {
        #expect(adapter.worlds.packageActorSpace(.player) == nil, "no world is loaded")
        let session = FakeGameSessionPort()
        session.locomotion.status.feetPosition = SIMD3(10, 0, 0)
        host.gameSession = session
        host.fakeStreamer.worldspaceEditorID = "Tamriel"
        #expect(adapter.worlds.packageActorSpace(.player) == .worldspace("tamriel"))
        let interior = FakeCellScenePort()
        interior.location = .interior(FormID(0x40))
        host.fakeStreamer.interiorScene = interior
        #expect(adapter.worlds.packageActorSpace(.player) == .interior(FormID(0x40)))
    }
}
