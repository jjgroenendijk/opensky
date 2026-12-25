// DETH chunk: actor death in the native save.
// An older build must still load the save, which the renamed-tag case
// simulates, and `RDLT` must gain no entry for a reference whose only
// component is this one.
// A corpse comes back dead, where and how it settled, without its bone pose.

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RagdollDeathSaveTests {
    private let corpse = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_3BAC)
    private let looted = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_3BAD)

    private func settled() -> ActorDeathState {
        ActorDeathState.justDied.settled(
            at: SIMD3(1200.5, -340.25, 68.75),
            orientation: simd_quatf(angle: .pi / 3, axis: SIMD3(0, 0, 1))
        )
    }

    /// A snapshot with three shapes: a settled corpse whose only delta is its
    /// death, a looted corpse still falling (so no resting transform), and an
    /// ordinary reference that never died.
    private func snapshot() -> WorldStateSnapshot {
        let entries = [
            OpenSkySaveFixture.entry(
                key: corpse,
                cell: OpenSkySaveFixture.whiterun,
                components: [settled().erased]
            ),
            OpenSkySaveFixture.entry(
                key: looted,
                cell: OpenSkySaveFixture.whiterun,
                components: [ActorDeathState.justDied.looted.erased]
            )
        ]
        return OpenSkySaveFixture.snapshot(entries, bystanderCell: OpenSkySaveFixture.riverwood)
    }

    private func encode(_ snapshot: WorldStateSnapshot) -> Data {
        OpenSkySaveFixture.encode(snapshot)
    }

    // MARK: - Round trip

    @Test func deathsSurviveAnEncodeAndDecode() throws {
        let original = snapshot()
        let file = try OpenSkySaveDecoder.decode(encode(original))
        #expect(file.snapshot == original)

        let delta = try #require(file.snapshot[corpse])
        #expect(delta.sortedKinds == [.death])
        #expect(delta.cell == OpenSkySaveFixture.whiterun)
        #expect(delta.component(ActorDeathState.self) == settled())
    }

    /// A corpse still falling when the save was written carries no resting
    /// transform, and comes back that way rather than with an invented one.
    @Test func aCorpseWithNoRestingPoseRoundTripsAsSuch() throws {
        let file = try OpenSkySaveDecoder.decode(encode(snapshot()))
        let state = try #require(file.snapshot[looted]?.component(ActorDeathState.self))
        #expect(state.isDead)
        #expect(state.wasLooted)
        #expect(state.restingTransform == nil)
    }

    /// Restoring a decoded save into a live store leaves the actor dead and
    /// posed at rest, which is the property the item's acceptance names.
    @Test func restoringASaveBringsTheCorpseBackDeadAndAtRest() throws {
        let file = try OpenSkySaveDecoder.decode(encode(snapshot()))
        let store = WorldStateStore()
        store.restore(from: file.snapshot)
        let state = try #require(store.component(ActorDeathState.self, for: corpse))
        #expect(state.isDead)
        let resting = try #require(state.restingTransform)
        let recorded = try #require(settled().restingTransform)
        #expect(resting.position == SIMD3(1200.5, -340.25, 68.75))
        // The rotation is compared against what the settle recorded rather than
        // against the quaternion it came from: `MatrixMath.eulerAngles` owns the
        // convention, and this suite is about the bytes surviving the trip.
        #expect(resting.rotation == recorded.rotation)
        #expect(resting.scale == recorded.scale)
        #expect(store.snapshot() == file.snapshot)
    }

    /// A cut body keeps its cut and the head's resting place across a save.
    @Test func aCutHeadSurvivesAnEncodeAndDecode() throws {
        var cut = settled()
        cut.severedNode = "NPC Head [Head]"
        cut.severedHeadRest = ReferenceTransformOverride(
            position: SIMD3(1210, -330, 60), rotation: SIMD3(0, 0.5, 1)
        )
        let snapshot = OpenSkySaveFixture.snapshot([
            OpenSkySaveFixture.entry(
                key: corpse, cell: OpenSkySaveFixture.whiterun, components: [cut.erased]
            )
        ], bystanderCell: nil)
        let file = try OpenSkySaveDecoder.decode(encode(snapshot))
        #expect(file.snapshot[corpse]?.component(ActorDeathState.self) == cut)
    }

    /// An actor that only put on the decapitation armour keeps it across a save.
    @Test func theDecapitationArmourSurvivesAnEncodeAndDecode() throws {
        var dressed = settled()
        dressed.wearsDecapitationArmour = true
        let snapshot = OpenSkySaveFixture.snapshot([
            OpenSkySaveFixture.entry(
                key: corpse, cell: OpenSkySaveFixture.whiterun, components: [dressed.erased]
            )
        ], bystanderCell: nil)
        let file = try OpenSkySaveDecoder.decode(encode(snapshot))
        #expect(file.snapshot[corpse]?.component(ActorDeathState.self) == dressed)
    }

    @Test func decodedEntriesStayInReferenceKeyOrder() throws {
        let file = try OpenSkySaveDecoder.decode(encode(snapshot()))
        #expect(file.snapshot.keys == file.snapshot.keys.sorted())
    }

    /// Two stores that reached the same end state write identical bytes.
    @Test func encodingIsDeterministic() {
        #expect(encode(snapshot()) == encode(snapshot()))
    }

    // MARK: - Additive-chunk tolerance

    /// A session in which nothing died writes no `DETH` chunk at all.
    @Test func aSaveWithNoDeathsCarriesNoChunk() {
        let encoded = encode(OpenSkySaveFixture.richSnapshot())
        #expect(OpenSkySaveFixture.offset(
            ofChunk: OpenSkySaveFormat.ChunkTag.deaths, in: encoded
        ) == nil)
    }

    /// The older-build case: the same file with the chunk tag renamed to one
    /// nothing knows decodes cleanly, losing only the deaths.
    @Test func anUnknownChunkTagIsSkippedByItsLength() throws {
        let encoded = encode(snapshot())
        let offset = try #require(OpenSkySaveFixture.offset(
            ofChunk: OpenSkySaveFormat.ChunkTag.deaths, in: encoded
        ))
        let renamed = OpenSkySaveFixture.patching(
            encoded, at: offset, with: Array("ZZZZ".utf8)
        )
        let file = try OpenSkySaveDecoder.decode(renamed)
        #expect(file.snapshot[corpse] == nil)
        #expect(file.snapshot[.plugin(name: "skyrim.esm", objectID: 1)] != nil)
    }

    /// `RDLT` must not carry a death component, so an older build restores the
    /// world without one rather than failing on an unknown tag.
    @Test func rdltRejectsADeathComponentTag() {
        #expect(WorldStateComponentKind.death.saveTag == nil)
    }

    // MARK: - Corruption

    @Test func anImpossibleEntryCountIsRejected() {
        var payload = BinaryWriter()
        payload.writeUInt32(0xFFFF_FFFF)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveDeathDecoder.decodeDeaths(payload.data)
        }
    }

    /// A truncated entry is a thrown error rather than a partial state: the
    /// resting transform says it is present and then the bytes run out.
    @Test func aTruncatedEntryIsRejected() {
        var payload = BinaryWriter()
        payload.writeUInt32(1)
        payload.writeUInt8(OpenSkySaveFormat.KeyTag.generated)
        payload.writeUInt64(0)
        payload.writeUInt8(OpenSkySaveFormat.CellTag.absent)
        payload.writeUInt8(1)
        payload.writeUInt8(0)
        payload.writeUInt8(1)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveDeathDecoder.decodeDeaths(payload.data)
        }
    }
}
