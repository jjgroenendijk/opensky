// What forbids a save or a load, by docs/skyrim/ui/system-menu.md#which-rows-can-be-chosen.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyScriptingInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct SaveRefusalsTests {
    private let host = SessionHost()
    private static let furniture = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x700)

    private var refusals: SaveRefusals {
        SaveRefusals(game: host)
    }

    private func sit(_ state: FurnitureUse.SitState, animationType: UInt32 = 1) {
        let use = FurnitureUse(
            sitState: state, animationType: animationType, entry: 0x10000,
            furniture: Self.furniture
        )
        (host.fakeIdleWorld.idles as? FakeIdlePort)?
            .furnitureResolution = FurnitureConditionResolution(uses: [.player: use])
    }

    @Test func anOpenMenuForbidsBoth() {
        #expect(!refusals.forbidSaving && !refusals.forbidLoading)
        host.fakeMenuMode.stack = MenuStack(identifiers: [.inventoryMenu, .systemMenu])
        #expect(refusals.forbidSaving && refusals.forbidLoading)
    }

    /// A horse carries its rider on a bone, and an actor as the vehicle does not count.
    @Test func onlyAVehicleThatIsNoActorForbidsALoad() throws {
        let vehicles = try #require(host.fakeVehicleWorld.vehicles as? FakeVehiclePort)
        vehicles.core.links = [
            .player: VehicleLink(carrier: Self.furniture, seat: .bone("SaddleBone"))
        ]
        #expect(!refusals.forbidLoading)
        vehicles.core.links = [
            .player: VehicleLink(
                carrier: Self.furniture, seat: .fixed(matrix_identity_float4x4)
            )
        ]
        #expect(refusals.forbidLoading)
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.furniture, subject: .actor(base: FormID(0x1))
        )
        #expect(!refusals.forbidLoading)
        #expect(!refusals.forbidSaving)
    }

    @Test(arguments: [
        (FurnitureUse.SitState.loading, true), (.readyToSit, true), (.sitting, false),
        (.readyToStand, false), (.notSitting, false)
    ])
    func aChairForbidsASaveWhileThePlayerSitsDown(state: FurnitureUse.SitState, isOn: Bool) {
        sit(state)
        #expect(refusals.forbidSaving == isOn)
    }

    @Test func aBedNeverStartsTheFurnitureCamera() {
        sit(.readyToSit, animationType: 2)
        #expect(!refusals.forbidSaving)
    }

    @Test func theThirdPersonKeywordKeepsTheCameraUntilThePlayerStands() {
        for state in [FurnitureUse.SitState.sitting, .readyToStand] {
            let use = FurnitureUse(
                sitState: state, animationType: 1, entry: 0, furniture: Self.furniture
            )
            #expect(SaveRefusals.furnitureCameraIsOn(use, forcesThirdPerson: true))
            #expect(!SaveRefusals.furnitureCameraIsOn(use, forcesThirdPerson: false))
        }
    }

    @Test func theFirstPersonKeywordNeverStartsTheFurnitureCamera() {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.playerControlLocks = PlayerControlLocks()
        bridge.formHasKeywordResult = true
        host.fakeScripts.bridge = bridge
        sit(.readyToSit)
        #expect(!refusals.forbidSaving)
        #expect(bridge.formHasKeywordCalls.map(\.keyword) == [SaveRefusals.forcesFirstPerson])
        bridge.formHasKeywordResult = false
        #expect(refusals.forbidSaving)
    }

    @Test func aWorkbenchNeverStartsTheFurnitureCamera() throws {
        let record = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x700,
            data: ESMFixture.field("NAME", Data([1, 7, 0, 0]))
                + ESMFixture.field("DATA", Data(count: 24))
        )))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.furniture, formID: FormID(0x700), isPersistent: false,
            record: .reference(record)
        )
        sit(.readyToSit)
        #expect(refusals.forbidSaving)
        host.fakeStreamer.residents.residentInteractionResult = PlacedInteraction(
            reference: FormID(0x700), base: FormID(0x701), position: .zero, name: "Forge",
            action: .use, actionLabel: "Use", sounds: nil,
            station: CraftingStation(
                workbench: Workbench(benchType: .createObject, skillIndex: 10), keywords: []
            )
        )
        #expect(!refusals.forbidSaving)
    }
}
