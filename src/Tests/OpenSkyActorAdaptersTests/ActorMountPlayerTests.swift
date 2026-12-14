// The actor, dragon flight, mount, player, and vehicle worlds read and drive their ports.

import OpenSkyActorAdapters
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct ActorMountPlayerTests {
    private let host = ActorHost()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    @Test func withoutALoopNoActorIsInCombat() {
        let actors = ActorWorldAdapter(game: host, stage: nil)
        #expect(!actors.isInCombat(Self.actor))
        #expect(!actors.isCasting(Self.actor))
        #expect(actors.combatActor(key: Self.actor) == nil)
        #expect(actors.riddenHorse() == nil)
        actors.setRiddenHorseSprintAllowed(true)
        #expect(!actors.isRiddenHorseSprinting())
        #expect(actors.playerCarriedWeight() == nil)
        #expect(host.fakeStreamer.residents.residentActorEntryCalls == [Self.actor])
    }

    @Test func flightForwardsToStreamerGraphsAndPackages() {
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        flight.flightReachedPackageTarget(Self.actor)
        flight.releaseFromFlight(Self.actor)
        flight.raiseFlightEvent("TakeOff", on: Self.actor)
        #expect(host.fakePackages.flightArrivedCalls == [Self.actor])
        #expect(host.fakeStreamer.actors.releaseRiddenActorCalls == [Self.actor])
        #expect(host.fakeActorGraphs.raiseCalls.map(\.event) == ["TakeOff"])
        #expect(flight.holdForFlight(Self.actor) == nil)
        #expect(flight.flightGroundHeight(at: .zero) == nil)
        #expect(!flight.isFlying(Self.actor))
        #expect(flight.landingClips(for: Self.actor, perch: nil).isEmpty)
        host.fakeStreamer.composition.maxHeightResult = 9728
        #expect(flight.flightMaxHeight(at: .zero) == 9728)
        host.fakeStreamer.isInterior = true
        #expect(flight.flightMaxHeight(at: .zero) == nil)
    }

    @Test func landingClipsBlendByTheDragonsTurnStillToMake() {
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        host.fakeIdleWorld.idles = host.fakeIdles
        host.fakeActorGraphs.variableResult = .real(0.252)
        host.fakeIdles.actionClipsResult = [
            ("FlyStopHasty", IdleClipTravel(travel: SIMD3(0, 2048, -2048), seconds: 1.5)),
            ("FlyStopHastyVertical", nil)
        ]
        let clips = flight.landingClips(for: Self.actor, perch: nil)
        #expect(clips.map(\.travel) == [SIMD3(0, 2048, -2048), .zero])
        #expect(clips.map(\.seconds) == [1.5, 0])
        #expect(host.fakeIdles.actionClipsCalls.map(\.variables) == [["TweenEntryDirection": 0.25]])
        #expect(flight.takeOffClips(for: Self.actor, action: "ActionFlyStart").count == 2)
        #expect(host.fakeIdles.actionClipsCalls.last?.action == "ActionFlyStart")
    }

    @Test func onlyAnAllowedFlierFliesPackages() {
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        host.fakeCombatWorld.actorFliesResult = true
        #expect(flight.actorFliesPackages(Self.actor))
        host.fakeCombatWorld.actorFliesResult = false
        #expect(!flight.actorFliesPackages(Self.actor))
    }

    @Test func anInactiveMountIgnoresActivation() {
        host.fakeMounts.settings = .vanilla
        let mounts = MountWorldAdapter(game: host, stage: nil)
        #expect(!mounts.takeActivation())
        #expect(!mounts.isMountActive)
        #expect(mounts.flyingMounts.isEmpty)
        #expect(mounts.riddenMount == nil)
        #expect(mounts.mountKind == nil)
        #expect(mounts.lookPitchRange(weaponOut: true)
            == MountSettings.vanilla.lookPitchRange(on: .horse, weaponOut: true))
        #expect(mounts.sittingMaximumLookDown == MountSettings.vanilla.sittingMaximumLookDown)
        #expect(mounts.lockCandidates().isEmpty)
        #expect(mounts.switchCandidates().isEmpty)
        #expect(mounts.allowsFlyingMountLandingRequests())
        #expect(mounts.cameraOffset == nil)
        #expect(mounts.riddenMountGate(of: Self.actor) == nil, "nothing rides it")
        #expect(!mounts.riddenMountMayStartCombat())
        #expect(mounts.enemyCandidates().isEmpty)
    }

    @Test func onlyALivingActorHasFeet() {
        let mounts = MountWorldAdapter(game: host, stage: nil)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.actor, feet: .one)
        #expect(mounts.livingActorFeet(Self.actor) == .one)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor,
            feet: .one,
            isDead: true
        )
        #expect(mounts.livingActorFeet(Self.actor) == nil)
    }

    @Test func withoutASessionThePlayerReadsHaveDefaults() {
        let player = PlayerWorldAdapter(game: host, stage: nil)
        host.fakeCombat.isWeaponDrawn = true
        #expect(player.playerWeaponsDrawn)
        #expect(player.isPlayerGrounded)
        #expect(player.firstPersonFOVYRadians == nil)
        #expect(player.firstPersonArmsEnabled == nil)
        #expect(!player.areFirstPersonArmsVisible)
        #expect(player.faceMorphSubject == nil)
        #expect(player.faceMorphPlaybacks.isEmpty)
        #expect(player.rigSource() == nil)
        #expect(player.playerLocomotion == nil)
    }

    @Test func vehicleCallsReachIdlesPackagesAndTheStreamer() {
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        vehicles.evaluatePackage(Self.actor)
        #expect(host.fakePackages.evaluateCalls == [Self.actor])
        #expect(vehicles.vehicleFormID(of: Self.actor) == nil)
        #expect(!vehicles.vehicleHasBone(Self.actor, named: "SaddleBone"))
        #expect(!vehicles.isInKillMove(Self.actor))
        vehicles.setPlayerAIDriven(true)
        #expect(vehicles.isPlayerAIDriven)
    }

    @Test func aBoneIsFoundOnTheActorsPlayback() {
        let playback = FakeActorAnimationPlaybackPort()
        playback.hasBoneResult = true
        host.playbacks[Self.actor] = playback
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        #expect(vehicles.vehicleHasBone(Self.actor, named: "SaddleBone"))
        #expect(playback.hasBoneCalls == ["SaddleBone"])
    }

    @Test func aSprintingPlayerCarriesTheEquippedLoad() {
        let actors = ActorWorldAdapter(game: host, stage: nil)
        let session = FakeGameSessionPort()
        session.locomotion.status.gaitValue = .sprint
        session.locomotion.status.horizontalVelocity = SIMD2(2, 0)
        host.gameSession = session
        #expect(actors.playerSprintLoad() == 0)
        session.locomotion.status.gaitValue = .walk
        #expect(actors.playerSprintLoad() == nil)
        actors.setPlayerSprintAllowed(true)
        #expect(session.locomotion.isSprintAllowed)
    }

    @Test func anOverencumberedPlayerCannotRunAndIsTold() {
        let actors = ActorWorldAdapter(game: host, stage: nil)
        let session = FakeGameSessionPort()
        host.gameSession = session
        actors.setPlayerOverencumbered(false)
        #expect(session.locomotion.isRunAllowed)
        #expect(host.fakeHud.showNotificationCalls.isEmpty)
        actors.setPlayerOverencumbered(true)
        #expect(!session.locomotion.isRunAllowed)
        #expect(host.fakeHud.showNotificationCalls == [
            "You are carrying too much to be able to run."
        ])
    }

    @Test func withoutActorRecordsAnActorHasNoName() {
        let actors = ActorWorldAdapter(game: host, stage: nil)
        #expect(actors.displayName(of: Self.actor, base: FormID(0x20)) == nil)
        #expect(actors.displayName(of: Self.actor, base: FormID(0x20)) == nil)
    }

    @Test func anActorWithoutASaddleIsACandidateThatCannotBeRidden() {
        let mounts = MountWorldAdapter(game: host, stage: nil)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.actor, feet: .one)
        let candidate = mounts.mountCandidate(Self.actor)
        #expect(candidate != nil)
        #expect(candidate?.saddleBone == nil)
        #expect(mounts.mountCandidate(.player) == nil)
        #expect(mounts.takeMount(Self.actor, kind: .horse, saddleBone: "SaddleBone") == nil)
        #expect(host.fakeStreamer.actors.takeRiddenActorCalls == [Self.actor])
        #expect(mounts.dismountOffset(of: Self.actor) == SIMD3(-50, 0, 65))
        #expect(!mounts.hidesPrompt(for: Self.actor))
    }

    @Test func withoutPlaybackOrIdlesAVehicleReadsNothing() {
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        #expect(vehicles.vehicleBone(of: .player, named: "NPC Head [Head]") == nil)
        host.playbacks[Self.actor] = FakeActorAnimationPlaybackPort()
        #expect(vehicles.vehicleBone(of: Self.actor, named: "NPC Head [Head]") == nil)
        #expect(vehicles.vehicleGround(at: SIMD3(0, 0, 100), excluding: [Self.actor]) == nil)
        vehicles.spinVehicleWheels(of: Self.actor, turns: VehicleWheelTurns())
        #expect(host.fakeStreamer.residentAnimatedVehiclesCallCount == 0)
        let idle = ResolvedFormID(plugin: "base.esm", objectID: 0x30)
        #expect(!vehicles.playIdle(idle, on: Self.actor))
        #expect(!vehicles.playIdle(idle, on: Self.actor, with: .player))
        #expect(!vehicles.playIdle(editorID: "IdleCartDriver", on: Self.actor, with: .player))
    }
}
