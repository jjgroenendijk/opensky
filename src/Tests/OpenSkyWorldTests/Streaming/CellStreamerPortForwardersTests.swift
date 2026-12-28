// The streamer answers each port call through the part that owns it. A streamer with no
// cell attached answers with empty values.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct CellStreamerPortForwardersTests {
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x9000)

    private let streamer = CellStreamerFixture.makeStreamer(
        runner: ManualCellBuildRunner(), radius: 0
    )

    @Test func anEmptyStreamerHoldsNoReferences() {
        #expect(streamer.activateChildren(of: Self.actor).isEmpty)
        #expect(streamer.referenceEntry(formID: FormID(0x9000)) == nil)
        #expect(streamer.referenceEntry(key: Self.actor) == nil)
        #expect(streamer.residentEntries().isEmpty)
        #expect(streamer.residentActorEntries().isEmpty)
        #expect(streamer.pluginPlacement(of: Self.actor) == nil)
        // The second read answers from the remembered placement.
        #expect(streamer.pluginPlacement(of: Self.actor) == nil)
        #expect(streamer.cellLocation(of: Self.actor) == nil)
        #expect(streamer.residentReferenceCount == 0)
        #expect(streamer.residentAnimatedVehicles().isEmpty)
        #expect(streamer.residentWorldspace == streamer.worldspaceEditorID)
        #expect(streamer.playerCellLocation == nil, "no cell has streamed in")
    }

    @Test func aReferenceSourceWithoutCellsNamesNoPlayerCell() {
        #expect(BareReferenceSource().playerCellLocation == nil)
        #expect(BareReferenceSource().residentWorldspace == nil)
        #expect(BareReferenceSource().enableParent(formID: FormID(0x210)) == nil)
    }

    /// An exterior home names its worldspace, so a city cell is not read as Tamriel's.
    @Test func aPluginHomeOutsideNamesItsWorldspace() throws {
        let fixtures = try CellSceneFixture()
        let plugin = try ESMFile(data: fixtures.plugin(
            worldspaceEditorID: "RiftenWorld",
            temporaryRefs: fixtures.refrRecord(formID: 0x210, base: 0x100)
        ))
        streamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        let home = try #require(streamer.pluginPlacement(
            of: .plugin(name: "Skyrim.esm", objectID: 0x210)
        ))
        #expect(home.home == .exterior(CellCoordinate(x: 0, y: 0)), "the cell its position is in")
        #expect(home.worldspace == "RiftenWorld")
        let parent = try #require(streamer.enableParent(formID: FormID(0x210)))
        #expect(parent.key == .plugin(name: "skyrim.esm", objectID: 0x210))
        #expect(parent.formID == home.entry.formID)
    }

    @Test func anEmptyStreamerHasNothingInFlight() {
        #expect(!streamer.startAreaReady)
        #expect(streamer.inFlightCellCount == 0)
        #expect(streamer.pendingCompletionCount == 0)
        #expect(streamer.queuedRequestCount == 0)
        #expect(streamer.triggerEdgeLines.isEmpty)
        #expect(!streamer.isInterior)
    }

    @Test func callsOnAnEmptyStreamerChangeNothing() {
        streamer.setActorProps([ActorPropAttachment(modelPath: "a.nif", bone: "b")], on: FormID(1))
        streamer.poseMovingCollision(bones: { _ in nil }, childMove: { _ in nil })
        streamer.leaveInterior(camera: .demo)
        #expect(!streamer.isInterior)
        #expect(streamer.residentReferenceCount == 0)
    }

    @Test func doorTransitionHooksAreStored() {
        streamer.onDoorTransitionStarted = { _ in }
        streamer.onDoorTransitionFinished = { _ in }
        #expect(streamer.onDoorTransitionStarted != nil)
        #expect(streamer.onDoorTransitionFinished != nil)
    }

    @Test func everyMovementHookIsStored() {
        let actors = streamer.actors
        actors.npcMovementConfiguration = .synthetic
        actors.onNPCLocomotionDrive = { _ in }
        actors.onNPCPosesChanged = { _ in }
        actors.onNPCDoorCrossing = { _, _ in }
        actors.onNPCLanding = { _, _ in }
        actors.onNPCCellHandoff = { _ in }
        actors.npcStandingActors = { [] }
        actors.npcMovementSpeeds = { _ in ActorMovementSpeeds() }
        actors.npcBodyHalfExtents = { _ in SIMD3(1, 1, 1) }
        actors.npcHeightScale = { _ in 1.1 }
        actors.npcBodySizing = { _ in .child }
        actors.npcWaterPushRace = { _ in .normal }
        let pose = TriggerActorPose(key: Self.actor, feet: .zero, yaw: 0, scale: 1)
        actors.npcTriggerActors = { [pose] }
        #expect(actors.npcTriggerActors?() == [pose])
        #expect(actors.onNPCDoorCrossing != nil)
        #expect(actors.onNPCLanding != nil)
        #expect(actors.onNPCCellHandoff != nil)
        #expect(actors.npcMovementSpeeds?(Self.actor) == ActorMovementSpeeds())
        #expect(actors.npcBodyHalfExtents?(Self.actor) == SIMD3(1, 1, 1))
        #expect(actors.npcHeightScale?(Self.actor) == 1.1)
        #expect(actors.npcBodySizing?(Self.actor) == .child)
        #expect(actors.npcWaterPushRace?(Self.actor) == .normal)
        #expect(actors.cellStreamer === streamer)
    }

    /// A horse is tested by its three body capsules, a person by one upright capsule.
    @Test func eachTriggerActorIsTestedByItsOwnBody() {
        let horse = ReferenceKey.plugin(name: "fixture.esm", objectID: 0x900)
        let person = ReferenceKey.plugin(name: "fixture.esm", objectID: 0x901)
        let actors = streamer.actors
        actors.npcMovementConfiguration = .synthetic
        actors.npcBodyHalfExtents = { $0 == horse ? SIMD3(30, 120, 70) : SIMD3(20, 20, 64) }
        let feet = SIMD3<Float>(100, 200, 0)

        let horseBody = actors.movers.triggerBody(
            of: TriggerActorPose(key: horse, feet: feet, yaw: 0, scale: 1)
        )
        let personBody = actors.movers.triggerBody(
            of: TriggerActorPose(key: person, feet: feet, yaw: 0, scale: 1)
        )

        #expect(horseBody.parts.count == 3)
        #expect(personBody.parts.count == 1)
        #expect(horseBody.bounds.max.x - horseBody.bounds.min.x
            > personBody.bounds.max.x - personBody.bounds.min.x)
    }
}

extension CellStreamerPortForwardersTests {
    /// A person placed at scale 2 keeps the human capsule; a creature's grows.
    @Test func onlyACreaturesBodyGrowsWithItsScale() {
        let actors = streamer.actors
        actors.npcMovementConfiguration = .synthetic
        actors.npcBodyHalfExtents = { _ in SIMD3(22, 14, 64) }
        actors.npcBodySizing = { _ in .person }
        let person = actors.movers.moverBody(Self.actor, scale: 2)
        #expect(person.capsule.radius == 18)
        #expect(person.capsule.height == 128)
        #expect(person.configuration.stepHeight.value == 31)
        actors.npcBodySizing = { _ in .creature }
        let creature = actors.movers.moverBody(Self.actor, scale: 2)
        #expect(creature.capsule.radius == 36)
        #expect(creature.capsule.height == 256)
        #expect(creature.configuration.stepHeight.value == 62)
    }
}

/// A reference source that knows no reference, so every default member answers.
private final class BareReferenceSource: PapyrusWorldReferenceSource {
    func referenceEntry(formID _: FormID) -> RuntimeReferenceEntry? {
        nil
    }

    func referenceEntry(key _: ReferenceKey) -> RuntimeReferenceEntry? {
        nil
    }

    func cellLocation(of _: ReferenceKey) -> CellSceneLocation? {
        nil
    }

    func activateChildren(of _: ReferenceKey) -> [ActivateChild] {
        []
    }

    func pluginPlacement(of _: ReferenceKey) -> PluginPlacement? {
        nil
    }
}
