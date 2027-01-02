// The part types the actor adapters hand their jobs to: without a session or records,
// each answers its empty default and drives no port.

@testable import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct ActorAdapterPartsTests {
    private let host = ActorHost()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    @Test func leavingEveryVehicleFreesTheRidingPlayer() {
        let session = FakeGameSessionPort()
        session.playerSeat = matrix_identity_float4x4
        session.playerWalkPath = [SIMD3(1, 2, 3)]
        host.gameSession = session
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        vehicles.setPlayerAIDriven(true)
        vehicles.ridesPlayer = true
        vehicles.leaveAllVehicles()
        #expect(!vehicles.isPlayerAIDriven)
        #expect(!vehicles.ridesPlayer)
        #expect(session.playerSeat == nil)
        #expect(session.playerWalkPath.isEmpty)
        #expect(host.fakeHud.setCartModeCalls == [false])
        // A chair, not a ride, holds this seat, so it stays.
        session.playerSeat = matrix_identity_float4x4
        vehicles.leaveAllVehicles()
        #expect(session.playerSeat != nil)
    }

    @Test func endingEveryRideTakesThePlayerOffAHorse() {
        let session = FakeGameSessionPort()
        let locomotion = FakeLocomotionBridgePort()
        session.locomotion = locomotion
        session.playerSeat = matrix_identity_float4x4
        host.gameSession = session
        host.fakeMounts.resetResult = Self.actor
        let graphs = FakeActorGraphPort()
        host.fakeActorGraphWorld.graphs = graphs
        MountWorldAdapter(game: host, stage: nil).endRides()
        #expect(session.playerSeat == nil)
        #expect(graphs.giveBackCalls == [Self.actor])
        #expect(host.fakeVehicleWorld.leaveAllVehiclesCallCount == 1)
        #expect(locomotion.restartGraphsCallCount == 1)
    }

    /// Off a cart seat there are no seat look rules and no wheel bumps to read.
    @Test func withoutACartSeatTheSeatLookHasNoRules() {
        let look = VehicleSeatedLook(game: host, lookDownLimit: 0.7)
        #expect(look.rules() == nil)
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        #expect(vehicles.vehicleWheelBumps(of: Self.actor).isEmpty)
    }

    @Test func theDecapitateEventCutsTheActorsHead() {
        (host.fakeIdleWorld.idles as? FakeIdlePort)?.endKillMoveHoldResult = .notHeld
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        vehicles.handleBodyEvent("SoundPlay", from: Self.actor)
        #expect(host.fakeRagdoll.decapitateCalls.isEmpty)
        vehicles.handleBodyEvent("decapitate", from: Self.actor)
        #expect(host.fakeRagdoll.decapitateCalls == [Self.actor])
    }

    /// A werewolf's graph turns its pitch off and on with these two events.
    @Test func thePitchEventsSwitchTheActorsPitch() {
        (host.fakeIdleWorld.idles as? FakeIdlePort)?.endKillMoveHoldResult = .notHeld
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        vehicles.handleBodyEvent("DisableCharacterPitch", from: Self.actor)
        vehicles.handleBodyEvent("EnableCharacterPitch", from: Self.actor)
        #expect(host.fakeStreamer.actors.setCharacterPitchCalls.map(\.enabled) == [false, true])
    }

    @Test func withoutASessionTheSeatViewTurnsNothing() {
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        vehicles.placePlayer(at: ReferenceTransformOverride(position: .zero))
        vehicles.setSittingRotation(degrees: 30)
        #expect((host.fakeIdleWorld.idles as? FakeIdlePort)?.idleBoneCalls.isEmpty == true)
    }

    /// A rider off its cart falls by the actor movement, and the player's view turns north.
    @Test func theEndOfACartExitDropsTheRiderAndTurnsTheView() {
        let session = FakeGameSessionPort()
        session.freeFlyCamera = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.gameSession = session
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        vehicles.run([.followerFalls(Self.actor), .turnPlayerView(heading: 0)])
        let knocks = host.fakeStreamer.actors.knockActorCalls
        #expect(knocks.map(\.actor) == [Self.actor])
        #expect(knocks.map(\.velocity) == [.zero])
        #expect(abs(session.freeFlyCamera.yaw - .pi / 2) < 0.0001)
    }

    @Test func aScriptMoveEndsTheWalkAndPlacesTheActor() {
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        let pose = ReferenceTransformOverride(position: SIMD3(1, 2, 3))
        vehicles.placeScriptMoved(Self.actor, at: pose)
        let actors = host.fakeStreamer.actors
        #expect(actors.placeMovedActorCalls.map(\.actor) == [Self.actor])
        #expect(actors.placeMovedActorCalls.map(\.transform) == [pose])
    }

    @Test func aFollowerStayingInItsCellWritesNoState() {
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        host.fakeStreamer.cellLocationResult = .exterior(CellCoordinate(x: 0, y: 0))
        vehicles.vehicleFollowerMoved(
            Self.actor, to: ReferenceTransformOverride(position: SIMD3(5000, 10, 0))
        )
        #expect(host.fakeStreamer.requestRebuildCalls.isEmpty)
    }

    @Test func withoutALoaderAVehicleHasNoWheels() {
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        #expect(vehicles.vehicleWheels(of: Self.actor)?.isEmpty == true)
    }

    /// A rider's exit travel comes from the idle's root motion, held inside the clip.
    @Test func aRiderTravelReadsTheIdleRootMotion() {
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        let idles = FakeIdlePort.standing()
        host.fakeIdleWorld.idles = idles
        #expect(vehicles.vehicleRiderTravel(of: Self.actor) == nil)
        idles.rootMotionResult = (
            AnimationRootMotion(duration: 2, translations: [], rotations: []), elapsed: 5
        )
        let travel = vehicles.vehicleRiderTravel(of: Self.actor)
        #expect(travel?.offset == .zero)
        #expect(travel?.yaw == 0)
    }

    @Test func aWorldStepTicksTheControllersWithoutTraps() {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        objects.advance(0.5)
        #expect(host.fakeNodeControllers.tickCalls == [0.5])
        #expect(ObjectTrapContactStep(game: host).keyed([], for: .player).isEmpty)
    }

    @Test func anAttachedReferenceFollowsItsParentsPosedNode() throws {
        let session = FakeGameSessionPort()
        session.instancePosesValue = RenderInstancePoses()
        host.gameSession = session
        var node = matrix_identity_float4x4
        node.columns.3 = SIMD4(0, 0, 5, 1)
        host.fakeNodeControllers.posedNodeResult = node
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        objects.attachedReferences = {
            [CellAttachedReference(
                child: 0x21, parent: 0x10, node: "REF_ATTACH_NODE",
                parentPlacement: matrix_identity_float4x4
            )]
        }
        // The node is off its rest pose when the child attaches, so the child stays put.
        objects.advance(0.1)
        let attached = try #require(session.instancePoses.attachedMoves[0x21])
        #expect(attached.parent == 0x10)
        #expect(attached.delta.columns.3.z == 0)
        node.columns.3.z = 12
        host.fakeNodeControllers.posedNodeResult = node
        objects.advance(0.1)
        let move = try #require(session.instancePoses.attachedMoves[0x21])
        #expect(move.delta.columns.3.z == 7)
    }

    @Test func withoutASessionNoMetersArePublished() {
        let actors = ActorWorldAdapter(game: host, stage: nil)
        actors.hudMeters.publishHUDMeters(gameSession: nil)
        #expect(host.fakeHud.publishMetersCalls.isEmpty)
    }

    @Test func theDoorGateRegistersItsCheckAndItsRefusal() {
        let seam = FakeActivationGateSeamPort()
        seam.refusals = FrameSchedule()
        host.fakeStreamer.activationGate = seam
        let mounts = MountWorldAdapter(game: host, stage: nil)
        mounts.doorGate.registerDoorGate()
        #expect(seam.registerCalls == [.mount])
        host.fakeMounts.settings = .vanilla
        let door = PlacedInteraction(
            reference: FormID(0x500), base: FormID(0x300), position: .zero, name: "Door",
            action: .open, actionLabel: "Open", sounds: nil, voiceType: nil
        )
        let target = InteractionTarget(interaction: door, hitPosition: .zero, distance: 1)
        seam.refusals(ActivationRefusalEvent(target: target, refusal: .mounted))
        #expect(host.fakeMessages.postNotificationCalls == [MountSettings.vanilla.doorRefusal])
    }

    @Test func aRiderIsRefusedAtEachLoadDoor() {
        let gate = MountWorldAdapter(game: host, stage: nil).doorGate
        host.fakeMounts.isActive = true
        var door = PlacedInteraction(
            reference: FormID(0x500), base: FormID(0x300), position: .zero, name: "Door",
            action: .open, actionLabel: "Open", sounds: nil, voiceType: nil
        )
        let plain = InteractionTarget(interaction: door, hitPosition: .zero, distance: 1)
        #expect(gate.refusal(of: plain) == nil)
        door.isLoadDoor = true
        let load = InteractionTarget(interaction: door, hitPosition: .zero, distance: 1)
        #expect(gate.refusal(of: load) == .refusedUse, "it says nothing")
        door.isAutomaticDoor = true
        let target = InteractionTarget(interaction: door, hitPosition: .zero, distance: 1)
        #expect(gate.refusal(of: target) == .mounted)
        host.fakeMounts.isActive = false
        #expect(gate.refusal(of: target) == nil)
    }

    @Test func aMountOfUnknownRaceUsesTheFallbackDismount() {
        let mounts = MountWorldAdapter(game: host, stage: nil)
        #expect(mounts.dismountOffset(of: Self.actor) == RaceProperties.MountOffsets
            .fallbackDismount)
    }

    @Test func withoutAnIdentityThePlayerHasNoLookOrGraph() {
        let player = PlayerWorldAdapter(game: host, stage: nil)
        #expect(player.playerAppearanceOverride == nil)
        #expect(player.playerBehaviorProject == nil)
        #expect(player.playerLeftHand == nil)
        #expect(player.headTrackingSubjects.isEmpty)
        #expect(player.pathAhead(of: Self.actor) == nil)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<ActorResourcePath>.vanilla
        #expect(player.firstPersonSkeletonPath.lowercased().hasSuffix("skeleton.nif"))
    }

    @Test func withoutARendererOrRecordsNoIdlePlacesAreKnown() {
        let idles = IdlePlacementAdapter(game: host)
        #expect(idles.idleReferencePlacements() == nil)
        #expect(idles.packageIdleList(FormID(0x10)) == nil)
    }

    @Test func withoutResidentActorsNoActorMakesASound() {
        let events = ActorGraphGraphEventsAdapter(game: host, state: ActorGraphPartState())
        #expect(events.actorSoundSources().isEmpty)
    }

    @Test func aGraphEventReachesEachListenerAsTheGraphRaisedIt() {
        let actor = ReferenceKey.generated(7)
        let events = ActorGraphGraphEventsAdapter(game: host, state: ActorGraphPartState())
        events.actorGraphFired("2_KillActor", from: actor)
        #expect(host.fakeDragonFlight.handleCalls.map(\.name) == ["2_KillActor"])
        #expect(host.fakeVehicleWorld.handleBodyEventCalls.map(\.actor) == [actor])
        #expect(host.fakeIdleWorld.handleFurnitureEventCalls.map(\.name) == ["2_KillActor"])
    }

    /// The activate action tells the actor's door trip when the hand is on the door.
    @Test func activationDoneReachesTheDoorTrip() {
        let actor = ReferenceKey.generated(7)
        let events = ActorGraphGraphEventsAdapter(game: host, state: ActorGraphPartState())
        let actors = host.fakeStreamer.actors
        events.actorGraphFired("IdleStop", from: actor)
        #expect(actors.noteActivationDoneCalls.isEmpty)
        events.actorGraphFired("activationdone", from: actor)
        #expect(actors.noteActivationDoneCalls == [actor])
    }

    @Test func thePlayerSpeedScaleReadsWornWeightAndTheDrawnWeapon() {
        let host = ActorHost()
        let store = GameSettingStore(plugins: [])
        let speeds = MovementSpeedSettings.resolve(store: store)
        let scale = PlayerSpeedScale.provider(settings: store, game: host)
        #expect(scale() == speeds.movement(wornWeight: 0, weaponDrawn: false, speedMult: 100))
        host.fakeInventory.armourWeights.playerWornArmourWeight = 50
        host.fakeCombat.isWeaponDrawn = true
        #expect(scale() == speeds.movement(wornWeight: 50, weaponDrawn: true, speedMult: 100))
    }

    @Test func withoutDataTheFlightStepRunsAndNoWheelsLoad() {
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        DragonFlightWorldAdapter.FlightSetup.flightStep(flight)(0.5)
        #expect(host.fakeDragonFlight.tickCalls == [0.5])
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        #expect(VehicleWorldAdapter.WheelTick(owner: vehicles).wheelLoader() == nil)
    }
}
