// Who the player may mount, how a ridden mount steers, and what a rider may not do.

@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

struct MountRulesTests {
    private static func candidate(_ change: (inout MountCandidate) -> Void = { _ in })
        -> MountCandidate
    {
        var candidate = MountCandidate()
        candidate.saddleBone = "SaddleBone"
        candidate.hasHorseKeyword = true
        change(&candidate)
        return candidate
    }

    @Test func aHorseWithASaddleIsMounted() {
        #expect(MountRules.decide(Self.candidate(), isRiding: false)
            == .mount(.horse, saddleBone: "SaddleBone", steals: false))
        let owned = Self.candidate { $0.ownership = .other }
        #expect(MountRules.decide(owned, isRiding: false)
            == .mount(.horse, saddleBone: "SaddleBone", steals: true))
    }

    @Test func aDragonWhoseRiderDrivesItRidesAsAHorse() {
        let dragon = Self.candidate {
            $0.hasHorseKeyword = false
            $0.isDragon = true
            $0.allowMountActor = 1
            $0.isInDragonWorldspace = true
        }
        #expect(MountRules.decide(dragon, isRiding: false)
            == .mount(.dragon, saddleBone: "SaddleBone", steals: false))
        var driven = dragon
        driven.riderDrives = true
        #expect(MountRules.decide(driven, isRiding: false)
            == .mount(.horse, saddleBone: "SaddleBone", steals: false))
    }

    @Test func aRefusalNamesItsReason() {
        #expect(MountRules.decide(Self.candidate(), isRiding: true) == .refuse(.alreadyRiding))
        #expect(MountRules.decide(nil, isRiding: false) == .refuse(.notLoaded))
        let dead = Self.candidate { $0.isDead = true }
        let bare = Self.candidate { $0.saddleBone = nil }
        let ridden = Self.candidate { $0.isRidden = true }
        #expect(MountRules.decide(dead, isRiding: false) == .refuse(.dead))
        #expect(MountRules.decide(bare, isRiding: false) == .refuse(.noSaddle))
        #expect(MountRules.decide(ridden, isRiding: false) == .refuse(.ridden))
    }

    @Test func aDragonNeedsAllowMountActor() {
        let dragon = Self.candidate {
            $0.isDragon = true
            $0.hasHorseKeyword = false
            $0.saddleBone = "NPC Saddlebone"
        }
        #expect(MountRules.decide(dragon, isRiding: false) == .refuse(.needsPerk))
        var tamed = dragon
        tamed.allowMountActor = 1
        #expect(MountRules.decide(tamed, isRiding: false) == .refuse(.wrongPlace))
        tamed.isInDragonWorldspace = true
        #expect(MountRules.decide(tamed, isRiding: false)
            == .mount(.dragon, saddleBone: "NPC Saddlebone", steals: false))
        tamed.isFlying = true
        #expect(MountRules.decide(tamed, isRiding: false) == .refuse(.flying))
    }

    @Test func steeringTurnsWithTheAngleControllerAndNeverBacksUp() {
        let limits = MountRules.TurnLimits(maximumRate: 1, accelerationTime: 0.25)
        var controller = MountRules.MountTurn(limits: limits, deltaTime: 0.1)
        let ahead = MountRules.steer(
            heading: 0, push: (1, 0), cameraYaw: 0, turn: &controller
        )
        #expect(ahead == MountSteer(heading: 0, throttle: 1))
        // The angular acceleration is 1 / 0.25 = 4 rad/s², so the first frame turns 0.04.
        let back = MountRules.steer(
            heading: 0, push: (-1, 0), cameraYaw: 0, turn: &controller
        )
        #expect(abs(abs(back.heading) - 0.04) < 0.0001)
        #expect(back.throttle == 1)
        var resting = MountRules.MountTurn(limits: limits, deltaTime: 0.1)
        let still = MountRules.steer(
            heading: 0.5, push: (0, 0), cameraYaw: 2, turn: &resting
        )
        #expect(still == MountSteer(heading: 0.5, throttle: 0))
    }

    @Test func theAskedSpeedRampsOverOneSecond() {
        #expect(abs(MountRules.rampThrottle(0, toward: 1, deltaTime: 0.25) - 0.25) < 1e-6)
        #expect(abs(MountRules.rampThrottle(1, toward: 0, deltaTime: 0.5) - 0.5) < 1e-6)
        #expect(MountRules.rampThrottle(0.9, toward: 1, deltaTime: 0.5) == 1)
        #expect(MountRules.rampThrottle(0.3, toward: 1, deltaTime: 0) == 0.3)
    }

    @Test func wantedTurnIsTheAngleToThePushedDirection() throws {
        let left = try #require(
            MountRules.wantedTurn(heading: 0, forward: 0, right: -1, cameraYaw: 0)
        )
        #expect(abs(left - .pi / 2) < 1e-5)
        #expect(MountRules.wantedTurn(heading: 0, forward: 0, right: 0, cameraYaw: 0) == nil)
    }

    @Test func aRiderCameraSitsAtTheRaceOffset() {
        let race = SIMD3<Float>(0, -300, 0)
        let level = ThirdPersonCamera.idealOffset(
            yaw: 0, pitch: 0, framing: race,
            distance: ThirdPersonCamera.mountDistance(155, pitch: 0)
        )
        #expect(simd_distance(level, SIMD3(-455, 0, 0)) < 0.01)
        let down = ThirdPersonCamera.idealOffset(
            yaw: 0, pitch: -.pi / 2, framing: race,
            distance: ThirdPersonCamera.mountDistance(155, pitch: -.pi / 2)
        )
        #expect(abs(simd_length(down) - 555) < 0.01)
    }

    @Test func aRefusalCoversKnockdownDistanceAndTheKeyword() {
        let down = Self.candidate { $0.isKnockedDown = true }
        let far = Self.candidate { $0.distance = 3001 }
        let cart = Self.candidate { $0.hasHorseKeyword = false }
        #expect(MountRules.decide(down, isRiding: false) == .refuse(.knockedDown))
        #expect(MountRules.decide(far, isRiding: false) == .refuse(.tooFar))
        #expect(MountRules.decide(cart, isRiding: false) == .refuse(.notMount))
        let near = Self.candidate { $0.distance = 3000 }
        #expect(MountRules.decide(near, isRiding: false)
            == .mount(.horse, saddleBone: "SaddleBone", steals: false))
    }

    @Test func aRiderKeepsWeaponsAndBowsOnly() {
        var input = CameraInput(dt: 0.1)
        input.attack = true
        input.sneak = true
        input.block = true
        input.shout = true
        input.jump = true
        let sword = MountRules.riderInput(input, rightHandType: 1)
        #expect(sword.attack && !sword.sneak && !sword.block && !sword.shout && !sword.jump)
        #expect(!MountRules.riderInput(input, rightHandType: 9).attack)
        #expect(!MountRules.riderInput(input, rightHandType: 0).attack)
        #expect(MountRules.isMountedWeapon(7) && MountRules.isMountedWeapon(12))
        #expect(!MountRules.isMountedWeapon(8) && !MountRules.isMountedWeapon(10))
    }

    /// The example of the docs: a horse at the origin that looks along +y.
    @Test func thePlaceToStepOffTurnsWithTheMount() {
        let offset = SIMD3<Float>(-113.479, 0, 65)
        let level = MountRules.dismountPlace(
            offset: offset, feet: .zero, yaw: .pi / 2, tilt: GroundTilt()
        )
        #expect(simd_distance(level, offset) < 0.001)
        let turned = MountRules.dismountPlace(
            offset: offset, feet: SIMD3(10, 0, 5), yaw: 0, tilt: GroundTilt()
        )
        #expect(simd_distance(turned, SIMD3(10, 113.479, 70)) < 0.001)
        // Nose down, the height above the mount moves the place forward.
        let nosingDown = MountRules.dismountPlace(
            offset: offset, feet: .zero, yaw: .pi / 2, tilt: GroundTilt(pitch: 0.3, roll: 0)
        )
        #expect(abs(nosingDown.y - 65 * sin(0.3)) < 0.001)
    }

    @Test func aChangeOfStanceRaisesItsEvent() {
        #expect(MountGraphNames.combatStanceEvent(from: false, to: true) == "combatStanceStart")
        #expect(MountGraphNames.combatStanceEvent(from: true, to: false) == "combatStanceStop")
        #expect(MountGraphNames.combatStanceEvent(from: true, to: true) == nil)
    }

    @Test func theSaddleNodeIsTheSaddleEntryOfTheBodyPartData() {
        #expect(MountGraphNames.saddleBone(of: [(1, "NPC Head"), (5, "NPC Saddlebone")])
            == "NPC Saddlebone")
        #expect(MountGraphNames.saddleBone(of: [(1, "NPC Head"), (nil, "Tail"), (5, nil)])
            == "SaddleBone")
        #expect(MountGraphNames.saddleBone(of: []) == "SaddleBone")
    }
}
