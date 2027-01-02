// The actor, dragon flight, mount, player, and vehicle worlds read and drive their ports.

import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyObjectAnimation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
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
        host.fakeActorGraphs.isStartingResult = true
        #expect(flight.flightGraphIsStarting(Self.actor))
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

    /// A patrol's Sky Marker reaches the flight with its heading and the patrol's radius.
    @Test func aPackagesFlightTargetReachesTheDragon() {
        let adapter = DragonFlightWorldAdapter(game: host, stage: nil).candidates
        let marker = SkyMarker(point: SIMD3(0, 0, 12671), yaw: 1)
        let actor = CombatActorObservation(key: Self.actor, feet: .zero)
        host.fakePackages.flightTargetResult = .skyMarker(marker, radius: 2048)
        #expect(adapter.candidate(actor).packageFlight == .skyMarker(marker, radius: 2048))
        host.fakePackages.flightTargetResult = .point(.zero)
        #expect(adapter.candidate(actor).packageFlight == .point(.zero))
        host.fakePackages.flightTargetResult = .perch(Self.actor)
        #expect(adapter.candidate(actor).packageFlight == .perch(Self.actor))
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
        #expect(!mounts.isDragonOrderWaiting && !mounts.isDragonFlightMarked)
        #expect(!mounts.isCellLoaded(at: .zero))
        #expect(!mounts.canDragonTravel)
        #expect(mounts.riddenTravelReads() == nil)
        mounts.run([
            .sayLine(Self.actor, "FMDR"), .endMountCombat(Self.actor),
            .steerMount(Self.actor, feet: .zero, yaw: 0, tilt: SIMD2(-0.2, 0)),
            .steerMount(Self.actor, feet: .zero, yaw: 0, tilt: nil)
        ])
        #expect(host.fakeStreamer.actors.tiltRiddenActorCalls.map(\.tilt) == [SIMD2(-0.2, 0)])
        #expect(host.fakeStoryWorld.sayTopicCalls.count == 1)
        #expect(mounts.riddenMount == nil)
        #expect(mounts.mountKind == nil)
        #expect(mounts.lookPitchRange(weaponOut: true)
            == MountSettings.vanilla.lookPitchRange(on: .horse, weaponOut: true))
        #expect(mounts.sittingMaximumLookDown == MountSettings.vanilla.sittingMaximumLookDown)
        #expect(mounts.lockCandidates().isEmpty)
        #expect(!mounts.canLock(Self.actor))
        #expect(mounts.allowsFlyingMountLandingRequests())
        #expect(mounts.cameraOffset == nil)
        #expect(mounts.riddenMountGate(of: Self.actor) == nil, "nothing rides it")
        #expect(!mounts.riddenMountMayStartCombat())
        #expect(mounts.enemyCandidates().isEmpty)
    }

    /// The dragon flies at its own cap in the worldspaces of the game's list.
    @Test func theFastWorldspacesComeFromTheList() throws {
        let list = FormListFixture.recordBytes(
            formID: 0x10, editorID: "DLC2TameDragonFastFlyingWorldspaces", entries: [0x20]
        )
        let records = FakeActorRecords()
        records.worldspaceIDs = [
            "Apocrypha": ResolvedFormID(plugin: "Base.esm", objectID: 0x20),
            "Tamriel": ResolvedFormID(plugin: "Base.esm", objectID: 0x3C)
        ]
        #expect(!records.fliesTamedDragonsFast(inWorldspace: "Apocrypha"))
        records.formListStore = try FormListStore(
            plugins: [("Base.esm", KeywordFixture.plugin(formLists: [list]))]
        )
        #expect(records.fliesTamedDragonsFast(inWorldspace: "Apocrypha"))
        #expect(!records.fliesTamedDragonsFast(inWorldspace: "Tamriel"))
        let mounts = MountWorldAdapter(game: host, stage: nil)
        #expect(!mounts.isActorFlying(Self.actor))
    }

    /// A seated player only gets up for a mount, also while it still gets out of the seat
    /// (docs/skyrim/world/riding.md#the-use-key-on-a-mount).
    @Test func aSeatedPlayerGetsUpAndDoesNotMount() {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.actor, feet: .one)
        host.fakeMagicWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.actor, subject: .actor(base: FormID(0x50)), cell: nil
        )
        host.fakeMagicWorld.actorHasKeywordResult = true
        host.fakeVehicleWorld.vehicleHasBoneResult = true
        host.fakeCrime.ownershipVerdictResult = .unowned
        let mounts = MountWorldAdapter(game: host, stage: nil)
        host.fakeFurniture.occupancies[.player] = FurnitureOccupancy(
            seat: PackageSeat(
                furniture: .generated(9), index: 0,
                seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
            ),
            entry: 1
        )
        #expect(mounts.mountOnActivation(Self.actor))
        #expect(host.fakeFurniture.standCalls.map(\.actor) == [.player])
        host.fakeFurniture.occupancies = [:]
        host.fakeFurniture.isLeavingSeatResult = true
        #expect(mounts.mountOnActivation(Self.actor))
        #expect(host.fakeMounts.mountCalls.isEmpty)
        host.fakeFurniture.isLeavingSeatResult = false
        #expect(mounts.mountOnActivation(Self.actor))
        #expect(host.fakeMounts.mountCalls == [Self.actor])
        #expect(host.fakeFurniture.standCalls.count == 1)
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

    @Test func theLockRefusesAnActorThatSitsOrIsDead() {
        let mounts = MountWorldAdapter(game: host, stage: nil)
        host.fakeIdleWorld.idles = host.fakeIdles
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.actor, feet: .one)
        #expect(mounts.canLock(Self.actor))
        #expect(!mounts.canLock(.player))
        host.fakeIdles.furnitureResolutionValue = FurnitureConditionResolution(uses: [
            Self.actor: FurnitureUse(
                sitState: .sitting, animationType: 1, entry: 1, furniture: nil
            )
        ])
        #expect(!mounts.canLock(Self.actor))
        host.fakeIdles.furnitureResolutionValue = .empty
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .one, isDead: true
        )
        #expect(!mounts.canLock(Self.actor))
    }

    @Test func thePairEndReachesAMountThatIsNotRiddenAnyMore() {
        let graphs = FakeActorGraphPort()
        host.fakeActorGraphWorld.graphs = graphs
        MountWorldAdapter(game: host, stage: nil).run([.endPair(Self.actor)])
        #expect(graphs.raiseCalls.map(\.event) == ["PairEnd"])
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
}

extension ActorMountPlayerTests {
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
        let playback = FakeActorAnimationPlaybackPort()
        host.playbacks[Self.actor] = playback
        #expect(vehicles.vehicleBone(of: Self.actor, named: "NPC Head [Head]") == nil)
        #expect(vehicles.vehicleGround(at: SIMD3(0, 0, 100), excluding: [Self.actor]) == nil)
        vehicles.run([.movePartsOfCart(Self.actor, moves: [:])])
        let bones = ["HarnessLeftBone": matrix_identity_float4x4]
        vehicles.run([.hangHarness(Self.actor, bones: bones)])
        #expect(playback.hangBonesCalls.map(\.count) == [1])
        #expect(host.fakeStreamer.residentAnimatedVehiclesCallCount == 0)
        let idle = ResolvedFormID(plugin: "base.esm", objectID: 0x30)
        host.fakeIdleWorld.idles = host.fakeIdles
        host.fakeIdles.playScriptedIdleResult = .graphRefused
        #expect(!vehicles.playIdle(idle, on: Self.actor))
        #expect(!vehicles.playIdle(idle, on: Self.actor, with: .player))
        #expect(host.fakeIdles.playScriptedIdleCalls.count == 2)
        #expect(!vehicles.startFeed(.vampire, by: Self.actor, on: .player), "no idle records")
        #expect(vehicles.playerFeed == nil)
    }
}

extension ActorMountPlayerTests {
    /// A flying dragon is steered with its pitch, its graph inputs are set, and its perch
    /// goes through the idle port as furniture.
    @Test func aFlyingDragonIsSteeredAndSeatedThroughItsPorts() {
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        host.fakeIdleWorld.idles = host.fakeIdles
        var state = DragonFlightState(feet: SIMD3(1, 2, 3), yaw: 0.5, phase: .cruising)
        state.speed = 2000
        state.verticalSpeed = 2000
        flight.moveFlying(Self.actor, state: state, inputs: [("Speed", .real(2000))])
        let steer = host.fakeStreamer.actors.steerRiddenActorCalls.last
        #expect(steer?.feet == SIMD3(1, 2, 3))
        #expect(abs((steer?.flightAngles?.x ?? 0) + .pi / 4) < 1e-5)
        #expect(host.fakeActorGraphs.setVariableCalls.map(\.name) == ["Speed"])
        #expect(host.fakeActorGraphs.setMotionCalls.last?.motion.isMoving == true)
        state.phase = .perched
        flight.moveFlying(Self.actor, state: state, inputs: [])
        #expect(host.fakeStreamer.actors.steerRiddenActorCalls.last?.flightAngles == .zero)

        let perch = DragonPerch(reference: .generated(40), feet: .zero, yaw: 0)
        host.fakeIdles.enterFurnitureInstantlyResult = true
        #expect(flight.enterPerchInstantly(Self.actor, on: perch))
        #expect(host.fakeIdles.enterFurnitureInstantlyCalls.last?.use.sitState == .loading)
        flight.recordPerch(Self.actor, on: perch)
        flight.recordPerch(Self.actor, on: nil)
        #expect(host.fakeIdles.recordFurnitureCalls.map(\.use?.furniture) == [perch.reference, nil])
        flight.leavePerch(Self.actor)
        #expect(host.fakeIdles.leaveFurnitureCalls.last?.exit == .instant)
    }

    /// While the graph sets `bSpeedSynced`, the root travel carries the graph's speed.
    @Test func theRootTravelCarriesTheGraphsSyncedSpeed() {
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        #expect(flight.flightRootTravel(of: Self.actor, collecting: true) == nil)
        host.fakeActorGraphs.takeRootTravelResult = GraphRootTravel(displacement: .zero, yawTurn: 0)
        host.fakeActorGraphs.variableResult = .real(7400)
        let travel = flight.flightRootTravel(of: Self.actor, collecting: true)
        #expect(travel?.syncedSpeed == 7400)
        host.fakeStreamer.residents
            .residentReferenceIndexResult = RuntimeReferenceIndex(entries: [])
        #expect(flight.dragonLandingMarkers().isEmpty)
        flight.killHeldDragon(Self.actor)
    }
}

extension ActorMountPlayerTests {
    /// An actor seen only by the combat loop still hands its effect graphs its ward's
    /// cast strength.
    @Test func anActorWithoutAGraphGivesItsEffectGraphsItsCastStrength() {
        let effects = EffectGraphWorldAdapter(game: host)
        #expect(effects.character(of: Self.actor) == nil)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: [10, 0, 0], name: "mage"
        )
        #expect(effects.character(of: Self.actor)?.castStrength == 0)
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.actor, subject: .actor(base: FormID(0x50)), cell: nil
        )
        host.fakeMagic.archetypeActions.castStrengthResult = 0.5
        #expect(effects.character(of: Self.actor)?.castStrength == 0.5)
    }

    /// A hazard's model runs its graph where the hazard is; one without a model runs none.
    @Test func aHazardRunsItsModelsGraph() {
        host.fakeEffects.visualEffectsValue = VisualEffectRuntime()
        let spec = HazardSpec(
            hazard: .generated(1), name: "Fire", spell: nil, radius: 1, lifetime: 1,
            targetInterval: 1
        )
        let hazard = ActiveHazard(
            id: .generated(2), spec: spec, position: SIMD3(1, 2, 3), source: .spawned
        )
        host.fakeEffects.hazards = [
            LiveHazard(number: 1, shown: ShownHazard(hazard, look: HazardLook(model: "wall.nif"))),
            LiveHazard(number: 2, shown: ShownHazard(hazard, look: HazardLook()))
        ]
        let graphs = EffectGraphWorldAdapter(game: host).attachedSubGraphs()
        #expect(graphs.map(\.modelPath) == ["wall.nif"])
        #expect(graphs.first?.anchor == .point(SIMD3(1, 2, 3)))
    }

    /// A flame's model runs its graph at the flame's place, with the length of the flame.
    @Test func aFlameRunsItsModelsGraph() {
        var place = matrix_identity_float4x4
        place.columns.3 = SIMD4(1, 2, 3, 1)
        host.fakeEffects.visualEffectsValue = VisualEffectRuntime()
        host.fakeEffects.flames = [LiveFlame(
            number: 1, model: "flame.nif", transform: place, light: nil, lengthShare: 0.25
        )]
        let graphs = EffectGraphWorldAdapter(game: host).attachedSubGraphs()
        #expect(graphs.map(\.modelPath) == ["flame.nif"])
        #expect(graphs.first?.variables == ["fFlameProjectileLength": 0.25])
        #expect(graphs.first?.anchor == .point(SIMD3(1, 2, 3)))
    }
}

extension ActorMountPlayerTests {
    /// The player's eyes always move, an NPC's only while its head has a target.
    @Test func theEyesOfAnNPCMoveOnlyWithALookTarget() throws {
        let player = PlayerWorldAdapter(game: host, stage: nil)
        #expect(player.eyesDrift(on: PlayerBody.actorFormID))
        #expect(!player.eyesDrift(on: FormID(0x500)))
        host.fakeStreamer.referenceEntryFormIDResult = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x500), isPersistent: false,
            record: .actor(placedActor(position: .zero))
        )
        #expect(!player.eyesDrift(on: FormID(0x500)))
        host.fakeHeadTracking.hasLookTargetResult = true
        #expect(player.eyesDrift(on: FormID(0x500)))
    }
}

extension ActorMountPlayerTests {
    /// A flying actor moves along its curve, and turns slower while it hovers.
    @Test func aFlyingActorReportsItsMotion() throws {
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        host.fakeDragonFlight.phaseResult = .grounded
        #expect(flight.flightMotion(of: Self.actor) == nil)
        let state = FakeDragonFlightStatePort()
        state.motion = DragonFlightMotion(velocity: [300, 0, 0], path: nil)
        host.fakeDragonFlight.flights = [Self.actor: state]
        host.fakeDragonFlight.phaseResult = .cruising
        let cruising = try #require(flight.flightMotion(of: Self.actor))
        #expect(cruising.velocity == [300, 0, 0])
        #expect(cruising.turnSpeed == flight.dragonFlightSettings.turnRate)
        host.fakeDragonFlight.phaseResult = .hovering
        #expect(flight.flightMotion(of: Self.actor)?.turnSpeed
            == flight.dragonFlightSettings.hoverTurnRate)
    }

    @Test func aMountThatIsNotLoadedIsRefused() {
        #expect(MountWorldAdapter(game: host, stage: nil).mountRefusal(of: Self.actor)
            == .notLoaded)
    }
}
