// What the streamer hands the adapters: an actor's inventory holder, the vehicle poses
// it keeps for the movement passes, and the cell-attach steps.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CellStreamerSeamTests {
    private static let actor = CellStreamerNPCMovementTests.actor

    @Test func onlyThePlayerAndResidentActorsHaveAnInventoryHolder() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        #expect(streamer.residents.inventoryHolder(of: .player) == .player)
        let holder = try #require(streamer.residents.inventoryHolder(of: Self.actor))
        #expect(holder.key == Self.actor)
        let base = try #require(streamer.residents.referenceEntry(key: Self.actor)?.placedActor?
            .base)
        #expect(holder.owner == .actor(base: base))
        let stranger = ReferenceKey.plugin(name: "test.esm", objectID: 0x9999)
        #expect(streamer.residents.inventoryHolder(of: stranger) == nil)
    }

    @Test func theVehicleRulesPublishIntoTheMovementState() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        let pose = ReferenceTransformOverride(
            position: SIMD3(300, 50, 0), rotation: SIMD3(0, 0, 1), scale: 1
        )
        streamer.actors.publishCarriedPoses([Self.actor: pose])
        streamer.actors.publishVehicleLinks([Self.actor: [0x9100]])
        streamer.actors.setVehiclePose(matrix_identity_float4x4, for: FormID(0x9100))
        #expect(streamer.npcMovementState.carried[Self.actor]?.position == pose.position)
        #expect(streamer.npcMovementState.vehicleLinkedActors == [Self.actor: [0x9100]])
        #expect(streamer.npcMovementState.vehiclePoses[FormID(0x9100)] == matrix_identity_float4x4)
    }

    /// Seated since its cell loaded, it has no pose of its own yet.
    @Test func aRiderThatNeverWalkedRestsWhereItsVehicleLetItOff() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        let pose = ReferenceTransformOverride(
            position: SIMD3(300, 50, 0), rotation: SIMD3(0, 0, 1), scale: 1
        )
        streamer.actors.publishCarriedPoses([Self.actor: pose])
        streamer.actors.restActor(Self.actor, at: pose)
        #expect(streamer.npcMovementState.carried.isEmpty)
        #expect(streamer.actors.npcTransform(for: Self.actor)?.position == pose.position)
    }

    @Test func aRegisteredAttachStepRunsWhenTheCellJoins() throws {
        var attached = 0
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker { streamer in
            streamer.events.onCellAttached.register(.scripts) { _ in attached += 1 }
        }
        #expect(attached == 1)
        #expect(streamer.cachedAssetCounts == nil)
    }
}
