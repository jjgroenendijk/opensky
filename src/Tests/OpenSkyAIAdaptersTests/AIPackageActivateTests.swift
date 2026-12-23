// What an Activate asks of the world: the reach a light or a map marker adds, the activate
// action, and an actor target that must be tried later
// (docs/skyrim/ai/activate-procedure.md).

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageActivateTests {
    private static let actor = PackageRuntimeFixture.key(0x20)
    private static let target = PackageRuntimeFixture.key(0x500)

    private let host = AIHost()
    private let idles = FakeIdlePort()
    private let adapter: AIWorldAdapter

    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        host.fakeIdleWorld.idles = idles
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.activateResult = PapyrusActivationOutcome.none
        host.fakeScripts.bridge = bridge
        host.fakeStreamer.referenceEntryKeyResult = try PackageRuntimeFixture.residentActor(
            0x500, base: 0x600
        )
        setSeat(of: Self.target, to: nil)
    }

    private func setSeat(of actor: ReferenceKey, to state: FurnitureUse.SitState?) {
        idles.furnitureResolution = FurnitureConditionResolution(
            uses: state.map {
                [actor: FurnitureUse(sitState: $0, animationType: 1, entry: 0, furniture: nil)]
            } ?? [:],
            records: [:], isAvailable: true
        )
    }

    /// A REFR of `base`, with an `XRDS` when it is given.
    private func extraReach(of base: UInt32, radius: Float? = nil) throws -> Float {
        var fields = PackageRuntimeFixture.formIDField("NAME", base)
            + ESMFixture.field("DATA", Data(count: 24))
        if let radius {
            var xrds = Data()
            xrds.appendFloat32(radius)
            fields += ESMFixture.field("XRDS", xrds)
        }
        let placed = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x31, data: fields)
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.target, formID: FormID(0x31), isPersistent: true, record: .reference(placed)
        )
        return adapter.worlds.packageExtraReach(of: Self.target)
    }

    @Test func aLightAndAMapMarkerAddToTheReach() throws {
        var light = Data()
        light.appendUInt32(0)
        light.appendUInt32(256)
        light.append(Data(count: 40))
        let record = ESMFixture.record("LIGH", formID: 0x70, data: ESMFixture.field("DATA", light))
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("LIGH", contents: record)
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", file)])
        )
        #expect(try extraReach(of: 0x70) == 256)
        #expect(try extraReach(of: 0x70, radius: 50) == 306)
        #expect(try extraReach(of: 0x10) == 1000)
        #expect(try extraReach(of: 0x10, radius: 400) == 400)
        #expect(try extraReach(of: 0x71) == 0)
        host.fakeStreamer.placedRecords = nil
        #expect(adapter.worlds.packageExtraReach(of: Self.target) == 0)
    }

    @Test func theActionIsPlayedAtTheTarget() {
        adapter.worlds.packageActorPlaysActivate(Self.actor, at: Self.target)
        #expect(idles.fireActionCalls.map(\.action) == ["ActionActivate"])
        #expect(idles.fireActionCalls.first?.target == Self.target)
    }

    private func activate(_ target: ReferenceKey) -> PackageActionResult {
        adapter.worlds.packageAction(.activate(target), actor: Self.actor)
    }

    @Test(arguments: [FurnitureUse.SitState.loading, .readyToSit, .readyToStand])
    func anActorThatChangesItsSeatIsTriedLater(state: FurnitureUse.SitState) {
        setSeat(of: Self.target, to: state)
        #expect(activate(Self.target) == .retry(afterSeconds: 0))
        setSeat(of: Self.target, to: .sitting)
        #expect(activate(Self.target) == .activated(count: 1))
    }

    @Test func thePlayerIsWaitedForWhileAnyOfTheTwoChangesASeat() {
        setSeat(of: .player, to: .readyToSit)
        #expect(activate(.player) == .retry(afterSeconds: 0))
        setSeat(of: Self.actor, to: .readyToStand)
        #expect(activate(.player) == .retry(afterSeconds: 0))
        #expect(host.fakeFurniture.standCalls.isEmpty)
    }

    @Test func thePlayerIsWaitedForWhileTheActorDoesNotSeeIt() {
        var hidden = DetectionPairState.unaware
        hidden.hasLineOfSight = false
        let pair = DetectionPairKey(observer: Self.actor, target: .player)
        host.fakePerception.perceptionResolutionResult = DetectionResolution(pairs: [pair: hidden])
        #expect(activate(.player) == .retry(afterSeconds: 0))
        hidden.hasLineOfSight = true
        host.fakePerception.perceptionResolutionResult = DetectionResolution(pairs: [pair: hidden])
        #expect(activate(.player) == .activated(count: 1))
    }
}
