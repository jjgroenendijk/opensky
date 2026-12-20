// Whether a package actor stands in a cell it owns: by its base, or by a faction in which
// it has the needed rank. See docs/skyrim/formats/packages.md#flags.

@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageOwnedCellTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let bridge = FakePapyrusWorldStateBridgePort()
    private static let actor = PackageRuntimeFixture.key(0x711)
    private static let base: UInt32 = 0x710
    private static let faction = FormID(0x720)

    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        host.fakeScripts.bridge = bridge
        host.fakeStreamer.referenceEntryKeyResult = try PackageRuntimeFixture.residentActor(
            0x711, base: Self.base
        )
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x900))
        bridge.referenceKeyResult = .generated(20)
    }

    @Test func aCellOfTheActorsOwnBaseIsOwned() {
        own(RecordOwnership(owner: FormID(Self.base)))
        #expect(adapter.worlds.packageActorStandsInOwnedCell(Self.actor))
    }

    @Test func aFactionCellNeedsTheRank() {
        own(RecordOwnership(owner: Self.faction, requiredRank: 2))
        bridge.factionRankResult = 1
        #expect(!adapter.worlds.packageActorStandsInOwnedCell(Self.actor))
        bridge.factionRankResult = 2
        #expect(adapter.worlds.packageActorStandsInOwnedCell(Self.actor))
        bridge.factionRankResult = Int8??.some(nil)
        #expect(!adapter.worlds.packageActorStandsInOwnedCell(Self.actor), "not a member")
    }

    private func own(_ ownership: RecordOwnership) {
        let scene = FakeCellScenePort()
        scene.owner = ownership
        host.fakeStreamer.residents.residentSceneResult = scene
    }
}
