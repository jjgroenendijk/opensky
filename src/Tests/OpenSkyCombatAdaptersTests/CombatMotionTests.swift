// The combat world moves actors, drives their graphs, and plays impacts through its ports.

import Foundation
import OpenSkyBehavior
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CombatMotionTests {
    private let host = CombatHost()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    /// A sweep tests the static shapes near its path; with none it hits nothing.
    @Test func aSweepAsksTheStreamerForNearbyShapes() {
        let query = ShapeSweepQuery.sphere(
            center: .zero, radius: 0.5, direction: SIMD3(1, 0, 0), maximumDistance: 10
        )
        #expect(adapter.motion.sweep(query) == nil)
        #expect(host.fakeStreamer.collision.staticCollisionCandidatesCalls.count == 1)
    }

    @Test func aFightTakesTheWalkerFromThePackage() {
        host.fakeStreamer.actors.moveActorResult = .immobile
        #expect(!adapter.movement.moveActor(Self.foe, to: .one))
        #expect(host.fakePackages.movementSettledCalls.isEmpty)
        host.fakeStreamer.actors.moveActorResult = .started
        #expect(adapter.movement.moveActor(Self.foe, to: .one))
        #expect(host.fakePackages.movementSettledCalls.map(\.reason) == [.halt])
    }

    @Test func aPackageOrDisabledAIKeepsAnActorOutOfCombat() {
        #expect(!adapter.movement.packageIgnoresCombat(Self.foe))
        #expect(!adapter.movement.isAIDisabled(Self.foe))
        host.fakeAiWorld.isAIDisabledResult = true
        #expect(adapter.movement.isAIDisabled(Self.foe))
        #expect(!adapter.movement.packageIgnoresCombat(Self.foe))
        host.fakeAiWorld.isAIDisabledResult = false
        host.fakePackages.ignoresCombatResult = true
        #expect(adapter.movement.packageIgnoresCombat(Self.foe))
    }

    @Test func theAimPointComesFromTheBodyPointsOfTheTarget() {
        #expect(adapter.combatAimPoint(at: .player, by: Self.foe, aimsLow: false) == nil)
        host.fakeAiWorld.combatAimPointResult = SIMD3(1, 2, 3)
        #expect(adapter.combatAimDrifts(at: .player, by: Self.foe).isEmpty)
        #expect(adapter.combatAimPoint(at: .player, by: Self.foe, aimsLow: true)
            == SIMD3(1, 2, 3))
        #expect(host.fakeAiWorld.combatAimPointCalls.map(\.aimsLow) == [false, true])
    }

    @Test func aPackageHoldsTheWeaponDrawnUnlessAIIsOff() {
        host.fakePackages.weaponDrawnActorsResult = [Self.foe]
        #expect(adapter.movement.packageWeaponDrawnActors() == [Self.foe])
        host.fakeAiWorld.isAIDisabledResult = true
        #expect(adapter.movement.packageWeaponDrawnActors().isEmpty)
    }

    @Test func aPackageGivesTheAreaItHolds() {
        let place = CombatHoldPlace(package: FormID(0x10), centre: .zero, radius: 128)
        host.fakePackages.combatHoldPlaceResult = place
        #expect(adapter.movement.packageHoldPlace(of: Self.foe) == place)
    }

    /// `BoundArrowPROJ` sets only Can Be Disabled: a use of a stuck one takes nothing.
    @Test func aStuckProjectileThatCannotBePickedUpRefusesTheUse() {
        let archery = FakeArcheryRuntimePort()
        host.fakeCombat.archery = archery
        let stuck = FormID(0xFF00_0007)
        #expect(adapter.stuckProjectileRefusal(for: stuck) == nil)

        archery.projectiles.activateStuckResult = StuckProjectileUse(
            allowsPickUp: false, disableSound: FormID(0x0005_5555), position: .zero
        )
        #expect(adapter.stuckProjectileRefusal(for: stuck) == .stuckProjectile)
        #expect(adapter.stuckProjectileRefusal(for: FormID(0x0001_397D)) == nil)
        #expect(archery.projectiles.activateStuckCalls == [.generated(7), .generated(7)])

        archery.projectiles.activateStuckResult = StuckProjectileUse(
            allowsPickUp: true, disableSound: nil, position: .zero
        )
        #expect(adapter.stuckProjectileRefusal(for: stuck) == nil)
    }

    /// The landing sound has no position; a landing without one plays nothing.
    @Test func aHardLandingAsksForItsSoundWithoutAPosition() throws {
        let session = FakeGameSessionPort()
        let sounds = FakeWorldAudioSoundDirectorPort()
        session.audio.soundDirector = sounds
        host.gameSession = session
        let landing = WalkLanding(height: 1400, speed: 3000)
        adapter.frames.landPlayer(landing)
        #expect(host.fakeCombat.applyFallCalls.count == 1)
        #expect(sounds.playAnimationSoundCalls.isEmpty)

        host.fakeCombat.lastFall = FallOutcome(
            actor: .player, height: 1400, speed: 3000, damage: 540
        )
        adapter.frames.landPlayer(landing)
        let call = try #require(sounds.playAnimationSoundCalls.first)
        #expect(call.editorID == "FSTLandHardHeavy")
        #expect(call.source == .player)
        #expect(call.position == nil)
    }

    @Test func theStuckProjectileCheckJoinsTheActivationGate() {
        let seam = FakeActivationGateSeamPort()
        host.fakeStreamer.activationGate = seam
        adapter.frames.registerStuckProjectileUse()
        #expect(seam.registerCalls == [.projectile])
    }

    @Test func movesGoThroughTheStreamer() {
        host.fakeStreamer.actors.moveActorResult = .started
        #expect(adapter.movement.moveActor(Self.foe, to: SIMD3(1, 2, 3)))
        #expect(adapter.movement.moveActor(Self.foe, to: SIMD3(1, 2, 3), pace: nil))
        #expect(adapter.movement.moveActor(Self.foe, to: SIMD3(1, 2, 3), pace: .run))
        #expect(adapter.movement.moveActor(Self.foe, to: SIMD3(1, 2, 3), pace: .fastWalk))
        #expect(host.fakeStreamer.actors.moveActorCalls.count == 4)
        adapter.movement.faceActor(Self.foe, toward: .zero)
        adapter.movement.lookActor(Self.foe, at: .player, seconds: nil)
        #expect(host.fakeHeadTracking.setLookCalls.map(\.target) == [.player])
        #expect(host.fakeHeadTracking.setLookCalls.map(\.slot) == [.exact])
        adapter.movement.lookActor(Self.foe, at: .player, seconds: 5)
        adapter.movement.lookActor(Self.foe, at: nil, seconds: nil)
        #expect(host.fakeHeadTracking.clearLookCalls.map(\.slot) == [.exact, .exact])
        host.fakeHeadTracking.holdsBodyResult = true
        adapter.movement.faceActor(Self.foe, toward: .zero)
        adapter.movement.stopActor(Self.foe)
        adapter.movement.resumePackage(for: Self.foe)
        #expect(host.fakeStreamer.actors.faceActorCalls.map(\.actor) == [Self.foe])
        #expect(host.fakeStreamer.actors.stopActorCalls == [Self.foe])
        #expect(host.fakePackages.resumeCalls == [Self.foe])
    }

    @Test func aPaceSetsTheGaitTheBlendAndTheBraking() throws {
        let actors = host.fakeStreamer.actors
        actors.moveActorResult = .started
        actors.repaceActorResult = true
        let point = SIMD3<Float>(1, 2, 3)
        adapter.movement.moveActor(Self.foe, to: point, pace: .sprint)
        #expect(actors.moveActorCalls.last?.gait == .sprint)
        let slow = CombatPace(level: 0.75, brakesHard: true)
        #expect(adapter.movement.repaceActor(Self.foe, to: point, pace: slow))
        let request = try #require(actors.repaceActorCalls.last)
        #expect(request.gait == .walk)
        #expect(request.walkRunBlend == -0.25)
        #expect(request.brakesHard)
        #expect(request.isCombat)
    }

    @Test func aMoveNearTheTargetLimitsWhereItsPathEnds() {
        let actors = host.fakeStreamer.actors
        actors.moveActorResult = .started
        let point = SIMD3<Float>(1, 2, 3)
        #expect(adapter.movement.moveActor(Self.foe, to: point, pace: .fastWalk, within: 64))
        #expect(actors.moveActorCalls.last?.endTolerance == 64)
        #expect(actors.moveActorCalls.last?.isCombat == true)
        #expect(adapter.movement.moveActor(Self.foe, to: point, pace: nil, within: 80))
        #expect(actors.moveActorCalls.last?.endTolerance == 80)
        actors.npcPathAheadResult = [point]
        #expect(adapter.movement.pathAhead(of: Self.foe) == [point])
        actors.npcPathPointResult = point
        #expect(adapter.movement.pathPoint(of: Self.foe) == point)
        #expect(adapter.movement.pathEnd(of: Self.foe, to: point) == nil)
        #expect(actors.npcCombatPathEndCalls.map(\.actor) == [Self.foe])
        actors.npcStandsOnNavmeshResult = true
        #expect(adapter.movement.standsOnNavmesh(Self.foe))
    }

    @Test func aChangeOfHandsPlaysTheForceEquipAction() {
        let idles = FakeIdlePort.standing()
        idles.actionEventResult = "WeapOutLeftReplaceForceEquip"
        host.fakeIdleWorld.idles = idles
        #expect(adapter.movement.actionEvent("ActionForceEquip", of: Self.foe)
            == "WeapOutLeftReplaceForceEquip")
        #expect(idles.actionEventCalls.map(\.action) == ["ActionForceEquip"])
    }

    @Test func aFightersSpeedsComeFromItsMover() throws {
        let actors = host.fakeStreamer.actors
        #expect(adapter.movement.walkRunSpeeds(of: Self.foe) == nil)
        actors.npcMovementSpeeds = { _ in ActorMovementSpeeds() }
        #expect(adapter.movement.walkRunSpeeds(of: Self.foe) == nil)
        let speeds = try #require(MovementType.Speeds(values: [
            80, 300, 80, 300, 100, 400, 70, 200, 3, 3, 3
        ]))
        actors.npcMovementSpeeds = { _ in ActorMovementSpeeds(speeds: speeds, multiplier: 2) }
        #expect(adapter.movement.walkRunSpeeds(of: Self.foe)
            == CombatWalkRunSpeeds(walk: 200, run: 800))
        #expect(adapter.movement.sideRunSpeeds(of: Self.foe)
            == CombatSideSpeeds(left: 600, right: 600))
        let animal = try #require(MovementType.Speeds(values: [
            0, 0, 0, 0, 100, 400, 70, 200, 3, 3, 3
        ]))
        actors.npcMovementSpeeds = { _ in ActorMovementSpeeds(speeds: animal) }
        #expect(adapter.movement.sideRunSpeeds(of: Self.foe)
            == CombatSideSpeeds(left: 400, right: 400))
        actors.npcMovementSpeeds = { _ in ActorMovementSpeeds() }
        #expect(adapter.movement.sideRunSpeeds(of: Self.foe) == nil)
    }

    /// A walker moves at its ramped speed; one held in place, or done, has none.
    @Test func thePresentSpeedComesFromTheMoverAndThePlayer() {
        #expect(adapter.movement.presentSpeed(of: Self.foe) == 0)
        let actors = host.fakeStreamer.actors
        let readout = { (state: NPCMovementState, moved: Float) in
            var readout = NPCMovementReadout(
                actor: Self.foe, state: state, feetPosition: .zero, yaw: 0, waypointIndex: 0,
                waypointCount: 1, gait: .run, repathCount: 0
            )
            readout.lastStep = NPCMoveStepReadout(speed: 330)
            readout.lastStep?.moved = SIMD3(moved, 0, 0)
            return readout
        }
        actors.npcMovementReadoutsResult = [readout(.moving, 5)]
        #expect(adapter.movement.presentSpeed(of: Self.foe) == 330)
        actors.npcMovementReadoutsResult = [readout(.moving, 0)]
        #expect(adapter.movement.presentSpeed(of: Self.foe) == 0)
        actors.npcMovementReadoutsResult = [readout(.arrived, 5)]
        #expect(adapter.movement.presentSpeed(of: Self.foe) == 0)
        #expect(adapter.movement.presentSpeed(of: .player) == 0)
        #expect(adapter.movement.walkRunSpeeds(of: .player) == nil)
        let session = FakeGameSessionPort()
        session.locomotion.walkRunSpeeds = (walk: 80, run: 370)
        session.locomotion.status.horizontalVelocity = SIMD2(300, 400)
        host.gameSession = session
        #expect(adapter.movement.presentSpeed(of: .player) == 500)
        #expect(adapter.movement.walkRunSpeeds(of: .player)
            == CombatWalkRunSpeeds(walk: 80, run: 370))
    }

    @Test func actorGraphEventsAndVariablesReachTheGraphs() {
        host.fakeActorGraphs.raiseResult = true
        #expect(adapter.movement.raiseActorGraphEvent("staggerStart", on: Self.foe))
        adapter.movement.writeActorGraphVariable(.real(1), named: "staggerMagnitude", on: Self.foe)
        #expect(host.fakeActorGraphs.raiseCalls.map(\.event) == ["staggerStart"])
        #expect(host.fakeActorGraphs.setVariableCalls.map(\.name) == ["staggerMagnitude"])
        host.fakeActorGraphs.variableResult = .bool(true)
        #expect(adapter.movement
            .actorGraphVariable(named: "IsAttackReady", on: Self.foe) == .bool(true))
        #expect(adapter.motion
            .actorGraphVariable(named: "IsEquipping", on: Self.foe) == .bool(true))
        #expect(host.fakeActorGraphs.variableCalls.map(\.name) == ["IsAttackReady", "IsEquipping"])
        host.fakeActorGraphs.handledResult = true
        #expect(adapter.motion.actorGraphHandled("WeapEquip", on: Self.foe) == true)
    }

    @Test func withoutASessionThePlayerGraphIsUntouched() {
        #expect(!adapter.movement.raisePlayerGraphEvent("attackStart"))
        adapter.movement.writePlayerGraphVariable(.bool(true), named: "IsAttacking")
        #expect(adapter.motion.actorGraphHandled("attackStart", on: .player) == false)
        #expect(adapter.motion.actorGraphVariable(named: "IsEquipping", on: .player) == nil)
        #expect(host.fakeActorGraphs.variableCalls.isEmpty, "the player has its own graph")
    }

    @Test func aStuckArrowIsHeldInPlace() {
        let arrow = ReferenceSpawnState(
            base: FormID(0x1397D), location: .interior(FormID(0x165A7)),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero)
        )
        host.fakeWorldState.allocateGeneratedKeyResult = .generated(7)
        #expect(adapter.movement.spawn(arrow, in: arrow.location, isLoose: true) == .generated(7))
        #expect(motionTypes.isEmpty, "a loose arrow falls")
        #expect(adapter.movement.spawn(arrow, in: arrow.location, isLoose: false) == .generated(7))
        #expect(motionTypes == [.keyframed])
    }

    private var motionTypes: [ReferenceMotionType] {
        host.fakeWorldState.setCalls.compactMap { $0.component as? ReferenceMotionType }
    }

    @Test func withoutFootstepRecordsThereIsNoImpact() {
        #expect(adapter.impact(dataSet: FormID(0x10), material: nil) == nil)
        #expect(adapter.impact(dataSetEditorID: "WPNBlade1HandImpactSet", material: nil) == nil)
    }
}

extension CombatMotionTests {
    /// A dragon follows its curve and turns at its flight's speed.
    @Test func aFlyingTargetMovesAsItsFlightDoes() {
        host.fakeStreamer.dynamicBodies = DynamicBodyWorld()
        #expect(adapter.movement.targetMotion(of: Self.foe) == TargetMotion())
        host.fakeStreamer.actors.npcMovement.turnRate = 6
        #expect(adapter.movement.turnSpeed(of: Self.foe) == 6)
        var flight = DragonFlightMotion(velocity: SIMD3(0, 300, 400), path: nil)
        flight.turnSpeed = 1.5
        host.fakeDragonFlightWorld.flightMotionResult = flight
        #expect(adapter.movement.targetMotion(of: Self.foe)
            == TargetMotion(velocity: SIMD3(0, 300, 400), routeSpeed: 500))
        #expect(adapter.movement.turnSpeed(of: Self.foe) == 1.5)
        host.fakeStreamer.actors.npcStraightPlaceResult = SIMD3(1, 2, 3)
        #expect(adapter.movement.straightPlace(from: .zero, to: .one, radius: 20)
            == SIMD3(1, 2, 3))
    }

    /// A later turn of a warning waits for the one that runs; an aim does not.
    @Test func aWarningTurnsByTheRaceAndAnAimWithinOneDegree() throws {
        let actors = host.fakeStreamer.actors
        host.fakeEffectsWorld.raceResult = try Self.race(angularTolerance: 45)
        adapter.movement.turnActor(Self.foe, toHeading: 1, as: .warningStart)
        adapter.movement.turnActor(Self.foe, toHeading: 1, as: .warning)
        actors.isActorTurningResult = true
        adapter.movement.turnActor(Self.foe, toHeading: 1, as: .warning)
        adapter.movement.turnActor(Self.foe, toHeading: 1, as: .aimedWeapon)
        #expect(actors.turnActorCalls.map(\.pace) == [.package, .package, .faceTarget])
        let degrees = actors.turnActorCalls.map { ($0.tolerance * 180 / .pi).rounded() }
        #expect(degrees == [5, 45, 1])
        host.fakeHeadTracking.holdsBodyResult = true
        adapter.movement.turnActor(Self.foe, toHeading: 1, as: .aimedWeapon)
        #expect(actors.turnActorCalls.count == 3)
    }

    private static func race(angularTolerance: Float) throws -> Race {
        var data = Data(count: 120)
        data.appendFloat32(angularTolerance)
        data.append(Data(count: 40))
        return try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x10, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
    }
}

extension CombatMotionTests {
    @Test func theTimeToAMarkComesFromTheActorsGraph() {
        host.fakeActorGraphs.secondsResult = 0.4
        #expect(adapter.movement.graphSeconds(
            until: "BowRelease", after: "attackRelease", on: Self.foe
        ) == 0.4)
        #expect(host.fakeActorGraphs.secondsCalls.map(\.mark) == ["BowRelease"])
        #expect(host.fakeActorGraphs.secondsCalls.map(\.event) == ["attackRelease"])
        #expect(host.fakeActorGraphs.secondsCalls.map(\.actor) == [Self.foe])
    }
}
