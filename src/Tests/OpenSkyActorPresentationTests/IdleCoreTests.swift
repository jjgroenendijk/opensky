// The idle runtime's pure rules: which actors use markers, which marker they
// take, how long an idle plays or whether it holds, and the readout wording.

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct IdleCoreTests {
    private static func marker(_ objectID: UInt32, at position: SIMD3<Float>, flags: UInt8 = 0)
        throws -> IdleMarkerPlacement
    {
        let record = try IdleMarker(record: ESMFixture.record("IDLM", formID: objectID, fields: [
            ("EDID", ESMFixture.zstring("Marker\(objectID)")), ("IDLF", ESMFixture.u8(flags))
        ]))
        return IdleMarkerPlacement(
            reference: .plugin(name: "test.esm", objectID: objectID),
            marker: ResolvedRecord(
                id: ResolvedFormID(plugin: "Test.esm", objectID: objectID),
                record: record, sourcePlugin: "Test.esm"
            ),
            position: position
        )
    }

    @MainActor @Test func aNewSessionForgetsWhoLeftWhichMarker() throws {
        let claims = IdleCoordinator.IdleMarkerClaims()
        let marker = try Self.marker(0x10, at: .zero)
        claims.leave(marker, actor: .generated(2), now: 0)
        #expect(claims.keeps(marker.reference, actor: .generated(2), now: 1))
        claims.forgetActors()
        #expect(!claims.keeps(marker.reference, actor: .generated(2), now: 1))
        #expect(claims.previous.isEmpty)
    }

    /// The player has no playback, so its idles load against this rig. The clip loader
    /// takes only a `.nif` path, and the graph project comes from the assets folder.
    @MainActor @Test func thePlayerRigIsTheHumanSkeletonFile() {
        #expect(IdleCoordinator.playerSkeletonPath
            == "meshes\\actors\\character\\character assets\\skeleton.nif")
        #expect(IdleCore.graphProject(skeletonMeshPath: IdleCoordinator.playerSkeletonPath)
            == "meshes\\actors\\character\\")
        #expect(IdleCoordinator.defaultStateEvent == "IdleForceDefaultState")
    }

    @Test func eachPlanVariantRollsTheMiddleOfItsSlot() throws {
        let idle = try IdleAnimation(record: ESMFixture.record("IDLE", formID: 1, fields: []))
        let record = ResolvedRecord(
            id: ResolvedFormID(plugin: "Test.esm", objectID: 1), record: idle,
            sourcePlugin: "Test.esm"
        )
        let first = IdlePlanKey(record)
        let last = IdlePlanKey(record, variant: IdlePlanKey.variants - 1)
        #expect(abs(first.roll - 0.5 / 12) < 0.0001)
        #expect(abs(last.roll - 11.5 / 12) < 0.0001)
        #expect(first != last)
    }

    @Test @MainActor func aPlanStillLoadingHasNeitherAPlanNorAFailure() throws {
        let idle = try IdleAnimation(record: ESMFixture.record("IDLE", formID: 1, fields: []))
        let record = ResolvedRecord(
            id: ResolvedFormID(plugin: "Test.esm", objectID: 1), record: idle,
            sourcePlugin: "Test.esm"
        )
        let loader = IdlePlanLoader { _ in throw AssetLoadFailure(reason: "no clip") }
        let loaded = loader.plan(for: IdlePlanKey(record))
        #expect(loaded.plan == nil)
        #expect(loaded.failure == nil)
    }

    @Test func sandboxAndTheIdleMarkerProcedureUseMarkers() {
        #expect(IdleCore.usesMarkers(.sandbox))
        #expect(IdleCore.usesMarkers(.useIdleMarker))
        #expect(!IdleCore.usesMarkers(.travel))
        #expect(!IdleCore.usesMarkers(nil))
    }

    @Test func anActorTakesTheNearestFreeMarkerInReach() throws {
        let near = try Self.marker(1, at: SIMD3(100, 0, 0))
        let nearer = try Self.marker(2, at: SIMD3(50, 0, 0))
        let far = try Self.marker(3, at: SIMD3(5000, 0, 0))
        let markers = [near, nearer, far]
        #expect(IdleCore.nearestFreeMarker(to: .zero, among: markers, claimed: [])?
            .reference == nearer.reference)
        #expect(IdleCore.nearestFreeMarker(
            to: .zero, among: markers, claimed: [nearer.reference]
        )?.reference == near.reference)
        #expect(IdleCore.nearestFreeMarker(
            to: .zero, among: markers, claimed: [nearer.reference], excluded: [near.reference]
        ) == nil)
    }

    @Test func aSandboxTakesMarkersInsideItsCylinderAwayFromTheLastOne() throws {
        let inside = try Self.marker(1, at: SIMD3(400, 0, 0))
        let besideLast = try Self.marker(2, at: SIMD3(-450, 0, 0))
        let high = try Self.marker(3, at: SIMD3(10, 0, 300))
        let outside = try Self.marker(4, at: SIMD3(700, 0, 0))
        let markers = [inside, besideLast, high, outside]
        var area = IdleSearchArea(
            center: .zero, radius: 500, height: -100 ... 150, minimumStep: 100
        )
        area.previous = SIMD3(-480, 0, 0)
        #expect(IdleCore.nearestFreeMarker(
            to: SIMD3(-480, 0, 0), among: markers, claimed: [], area: area
        )?.reference == inside.reference)
        #expect(IdleCore.nearestFreeMarker(
            to: .zero, among: markers, claimed: [inside.reference], area: area
        ) == nil)
        // A list that still serves tests the 3D distance and no height.
        #expect(!area.contains(high.position))
        area.isRetest = true
        #expect(area.contains(high.position) && !area.contains(outside.position))
        area.isRetest = false
        // The sandbox picked a farther marker, so the nearest one does not count.
        let near = try Self.marker(5, at: SIMD3(10, 0, 0))
        area.wanted = inside.reference
        #expect(IdleCore.nearestFreeMarker(
            to: .zero, among: markers + [near], claimed: [], area: area
        )?.reference == inside.reference)
    }

    @Test func markerFlagsSetTheOrderAndDoOnce() throws {
        let plain = try Self.marker(1, at: .zero)
        let flagged = try Self.marker(2, at: .zero, flags: 0x05)
        #expect(IdleCore.selectionOrder(of: plain.marker.record) == .random)
        #expect(IdleCore.selectionOrder(of: flagged.marker.record) == .sequence)
        #expect(!IdleCore.isDoOnce(plain.marker.record))
        #expect(IdleCore.isDoOnce(flagged.marker.record))
    }

    @Test func playLengthLoopsTheClipBetweenTheDataBounds() throws {
        let idle = try IdleAnimation(record: ESMFixture.record("IDLE", fields: [
            ("DATA", ESMFixture.u8(2, 4, 0, 0) + ESMFixture.u16(0))
        ]))
        let seconds = IdleCore.playSeconds(
            clipDuration: 1.5, properties: idle.properties, random: { $0 - 1 }
        )
        #expect(seconds == 6)
        #expect(IdleCore.playSeconds(clipDuration: 1.5, properties: nil, random: { _ in 0 }) == 1.5)
        #expect(IdleCore.nextSelection(after: 10, playSeconds: 6, timer: 20) == 30)
        #expect(IdleCore.nextSelection(after: 10, playSeconds: 6, timer: nil) == 16)
        #expect(IdleCore.nextSelection(after: 10, playSeconds: .infinity, timer: 20) == 30)
    }

    @Test func aLoopingStateHoldsUnlessTheIdleCountsLoops() throws {
        let looping = IdlePlaybackPlan(
            event: "IdleCartPrisonerCIdle", path: .namedClip, clipPath: "a.hkx", prop: .none,
            loops: true
        )
        var once = looping
        once.loops = false
        let counted = try IdleAnimation(record: ESMFixture.record("IDLE", fields: [
            ("DATA", ESMFixture.u8(2, 4, 0, 0) + ESMFixture.u16(0))
        ]))
        #expect(IdleCore.holds(looping, properties: nil))
        #expect(!IdleCore.holds(once, properties: nil))
        #expect(!IdleCore.holds(looping, properties: counted.properties))
    }

    @Test func aPlanPlaysItsFollowUpClipsAfterItsFirst() {
        let plan = IdlePlaybackPlan(
            event: "IdleChairSitting", path: .namedClip, clipPath: "a.hkx", prop: .none,
            followUps: [IdlePlanSegment(clipPath: "b.hkx", loops: true, triggers: [])]
        )
        #expect(plan.clipPaths == ["a.hkx", "b.hkx"])
        #expect(plan.followUps.last?.loops == true)
    }

    @Test func clipPathsFoldParentSegmentsAndFollowTheProject() {
        #expect(IdlePlaybackResolver.normalized(
            "meshes\\actors\\character\\..\\SharedKillMoves\\A.hkx"
        ) == "meshes\\actors\\sharedkillmoves\\a.hkx")
        #expect(IdlePlaybackResolver.projectFolder(
            of: "Actors\\Character\\Behaviors\\0_Master.hkx"
        ) == "meshes\\actors\\character\\")
        #expect(IdlePlaybackResolver.behaviorPath(
            "Behaviors\\MT_Behavior.hkx", project: "meshes\\actors\\wolf\\"
        ) == "meshes\\actors\\wolf\\behaviors\\mt_behavior.hkx")
        #expect(IdlePlaybackResolver.behaviorPath("notes.txt", project: "") == nil)
    }

    @Test func aTransEventFallsBackToTheIdleBehaviorClipOfItsStem() {
        #expect(IdlePlaybackResolver.namedClipPaths(
            event: "idle_A_sway_fastTrans", project: "meshes\\actors\\character\\"
        ) == [
            "meshes\\actors\\character\\animations\\idle_a_sway_fasttrans.hkx",
            "meshes\\actors\\character\\animations\\male\\mt_idle_a_sway_fast.hkx"
        ])
    }

    @Test func aPropBoneWithoutItsTagFindsTheTaggedSkeletonBone() {
        let bones = ["NPC Root [Root]", "NPC R Hand [RHnd]", "AnimObjectR"]
        #expect(IdlePlaybackResolver.skeletonBone("NPC R Hand", in: bones) == "NPC R Hand [RHnd]")
        #expect(IdlePlaybackResolver.skeletonBone("AnimObjectR", in: bones) == "AnimObjectR")
        #expect(IdlePlaybackResolver.skeletonBone("Tail", in: bones) == "Tail")
    }

    @Test func theReadoutNamesTheVerdictsAndThePath() {
        #expect(IdleReadout.verdictText(.rejected("GetIsID")) == "failed GetIsID")
        #expect(IdleReadout.pathText(.graphEvent(behaviorFiles: ["a", "MT_Behavior.hkx"]))
            == "graph event (MT_Behavior.hkx)")
        #expect(IdleReadout.propText(.attached(
            editorID: "AnimObjectLute", modelPath: "lute.nif", bone: "AnimObjectR"
        )) == "AnimObjectLute on AnimObjectR")
        #expect(IdleReadout.markersText(for: .unavailable) == "Idle markers: unavailable")
    }

    /// The `ActionActivate` tree holds the lever's idles beside the character's.
    @Test func anIdleBelongsToTheGraphOfItsBehaviorFile() {
        let character = "meshes\\actors\\character\\"
        #expect(IdleCore.idle(
            behaviorFile: "Actors\\Character\\Behaviors\\0_Master.hkx", belongsTo: character
        ))
        #expect(!IdleCore.idle(
            behaviorFile: "Furniture\\Clutter\\LeverAnimating\\Behaviors\\LeverPushBehavior.hkx",
            belongsTo: character
        ))
        #expect(IdleCore.idle(behaviorFile: nil, belongsTo: character))
    }

    @Test func theGraphProjectIsTheFolderAboveTheSkeletonAssets() {
        let character = "meshes\\actors\\character\\"
        #expect(IdleCore.graphProject(
            skeletonMeshPath: "Meshes\\Actors\\Character\\Character Assets\\skeleton.nif"
        ) == character)
        #expect(IdleCore.graphProject(
            skeletonMeshPath: "actors\\character\\character assets female\\skeleton_female.nif"
        ) == character)
        #expect(IdleCore.graphProject(
            skeletonMeshPath: "meshes\\actors\\canine\\character assets wolf\\skeleton.nif"
        ) == "meshes\\actors\\canine\\")
        #expect(IdleCore.graphProject(skeletonMeshPath: "meshes\\clutter\\bucket.nif") == nil)
    }
}
