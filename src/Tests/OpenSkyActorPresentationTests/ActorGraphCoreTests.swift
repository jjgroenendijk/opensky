// The rules of the per-actor behaviour graphs: the distance cutoff, the locomotion events a
// change of motion raises, the variables a step writes, and the race graph path.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyWorldInterface
import Testing

struct ActorGraphCoreTests {
    @Test func aGraphStepsEveryFrameNearAndLessOftenFurtherOut() {
        let cutoff = ActorGraphCutoff.standard
        #expect(cutoff.stepInterval(atDistance: 100) == 0)
        #expect(cutoff.stepInterval(atDistance: 1500) == ActorGraphCutoff.nearStepInterval)
        #expect(cutoff.stepInterval(atDistance: 3000) == ActorGraphCutoff.reducedStepInterval)
        #expect(cutoff.stepInterval(atDistance: 7000) == nil)
        #expect(cutoff.stepInterval(atDistance: 7000, isFlying: true) == 0.25)
        #expect(cutoff.stepInterval(atDistance: 100, isFlying: true) == 0)
    }

    @Test func theGraphDistanceIsNeverInsideTheFullRateDistance() {
        let cutoff = ActorGraphCutoff(fullRateDistance: 4000, maximumDistance: 1000)
        #expect(cutoff.maximumDistance == 4000)
    }

    @Test func aChangeOfMotionPerformsTheLocomotionActions() {
        let sprinting = ActorGraphMotion(isMoving: true, isSprinting: true)
        #expect(ActorGraphCore.actions(from: .still, to: sprinting) == [.moveStart, .sprintStart])
        #expect(ActorGraphCore.actions(from: sprinting, to: .still) == [.moveStop, .sprintStop])
        let sneaking = ActorGraphMotion(isSneaking: true)
        #expect(ActorGraphCore.actions(from: .still, to: sneaking) == [.sneak])
        #expect(ActorGraphCore.actions(from: .still, to: .still).isEmpty)
    }

    @Test func onlyTheGraphSetsItsCombatStance() {
        let drawn = ActorGraphMotion(isInCombatStance: true)
        #expect(ActorGraphCore.stanceEvent(from: .still, to: drawn) == "combatStanceStart")
        #expect(ActorGraphCore.stanceEvent(from: drawn, to: .still) == "combatStanceStop")
        #expect(ActorGraphCore.stanceEvent(from: drawn, to: drawn) == nil)
        let input = ActorGraphStepInput(motion: drawn, speed: 0, turnDelta: 0, deltaTime: 0.1)
        #expect(!ActorGraphCore.variables(input).contains { $0.name == "iCombatStance" })
    }

    @Test func aStandingActorWritesNoSpeed() {
        let input = ActorGraphStepInput(motion: .still, speed: 120, turnDelta: 0, deltaTime: 0.1)
        let speed = ActorGraphCore.variables(input).first { $0.name == "Speed" }?.value
        #expect(speed == .real(0))
        let npc = ActorGraphCore.variables(input).first { $0.name == "IsNPC" }?.value
        #expect(npc == .bool(true))
    }

    /// With the perspective unset, a drawn weapon takes the first-person branch of
    /// `1hm_behavior.hkx`.
    @Test func anActorIsAlwaysInThirdPerson() {
        let input = ActorGraphStepInput(motion: .still, speed: 0, turnDelta: 0, deltaTime: 0.1)
        let pairs = ActorGraphCore.variables(input).map { ($0.name, $0.value) }
        let written = Dictionary(uniqueKeysWithValues: pairs)
        #expect(written["IsFirstPerson"] == .bool(false))
        #expect(written["i1stPerson"] == .int(0))
        #expect(written["fIsFirstPerson"] == .real(0))
    }

    /// `mt_behavior.hkx` turns `weapAdj` into the body-weight layer weights.
    @Test func theWeightAndTheWornArmourReachTheGraph() {
        #expect(ActorGraphCore.weaponAdjust(weight: 0, worn: 0) == 0)
        #expect(ActorGraphCore.weaponAdjust(weight: 100, worn: 0) == 0.5)
        #expect(abs(ActorGraphCore.weaponAdjust(weight: 100, worn: 0.2) - 0.7) < 1e-6)
        #expect(ActorGraphCore.weaponAdjust(weight: 100, worn: 3) == 1)
        #expect(ActorGraphCore.weaponAdjust(weight: 100, worn: -4) == 0)
        #expect(ActorGraphCore.weaponAdjust(weight: .nan, worn: 0) == 0.25)
        var input = ActorGraphStepInput(motion: .still, speed: 0, turnDelta: 0, deltaTime: 0.1)
        input.weight = 100
        input.wornWeaponAdjust = 0.5
        let written = ActorGraphCore.variables(input).first { $0.name == "weapAdj" }?.value
        #expect(written == .real(1))
    }

    @Test func speedIsHorizontalTravelPerSecond() {
        #expect(ActorGraphCore.speed(from: [0, 0, 0], to: [30, 40, 99], seconds: 0.5) == 100)
        #expect(ActorGraphCore.speed(from: [0, 0, 0], to: [30, 40, 0], seconds: 0) == 0)
    }

    @Test func aDrivenActorThatDoesNotMoveStopsItsWalk() {
        var gait = ActorGraphGait()
        let walking = ActorGraphMotion(isMoving: true)
        for _ in 0 ..< 10 {
            gait.sample(0, seconds: 0.1, isDriven: true)
        }
        #expect(gait.isStalled)
        #expect(gait.shown(walking) == .still)
        gait.sample(120, seconds: 0.1, isDriven: true)
        #expect(!gait.isStalled)
        #expect(gait.shown(walking) == walking)
    }

    @Test func aWalkerKeepsItsWalkThroughAFrameWithoutAMove() {
        var gait = ActorGraphGait()
        for _ in 0 ..< 20 {
            gait.sample(100, seconds: 1.0 / 60, isDriven: true)
        }
        let settled = gait.speed
        gait.sample(0, seconds: 1.0 / 60, isDriven: true)
        #expect(gait.speed > settled * 0.8)
        #expect(!gait.isStalled)
    }

    @Test func aTurnTakesTheShortWayRound() {
        let turn = ActorGraphCore.turnDelta(from: 3, to: -3)
        #expect(abs(turn - (2 * Float.pi - 6)) < 0.0001)
    }

    @Test func aTurnIsDegreesPerSecond() {
        #expect(abs(ActorGraphCore.turnRate(radians: .pi / 60, seconds: 1.0 / 60) - 180) < 0.01)
        #expect(ActorGraphCore.turnRate(radians: 1, seconds: 0) == 0)
    }

    @Test func theRaceGraphPathIsUnderMeshes() {
        #expect(
            ActorGraphCore.projectPath(modelPath: "Actors/Canine/WolfProject.hkx")
                == "meshes\\actors\\canine\\wolfproject.hkx"
        )
    }
}
