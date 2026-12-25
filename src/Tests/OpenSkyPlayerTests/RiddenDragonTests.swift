// A ridden dragon: the rider's orders, the breath through the graph, Switch Target, the
// flight in the mount drive, and what a rider keeps of the input.

import OpenSkyFormatsESM
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class FakeDragonMountWorld: MountWorld {
    static let dragon = ReferenceKey.generated(200)
    static let enemy = ReferenceKey.generated(201)
    static let other = ReferenceKey.generated(202)
    var inView: ReferenceKey?
    var enemyFeet: SIMD3<Float>? = SIMD3(0, 2000, 0)
    var otherFeet: SIMD3<Float>?
    /// The lock's candidates; nil means the actor in view alone.
    var inRange: [ReferenceKey]?
    var allowsLanding = true
    var mayFight = true
    var hasRoom = true
    var enemies: [ReferenceKey] = []
    /// The response files' vanilla name for an event of the dragon's graph.
    var vanillaEvents: [String: String] = [:]

    func mountCandidate(_ key: ReferenceKey) -> MountCandidate? {
        guard key == Self.dragon else { return nil }
        var candidate = MountCandidate()
        candidate.saddleBone = "SaddleBone"
        candidate.isDragon = true
        candidate.allowMountActor = 1
        return candidate
    }

    func takeMount(_ key: ReferenceKey, kind: MountKind, saddleBone: String)
        -> PlayerMountDriveStart?
    {
        var start = PlayerMountDriveStart(
            mount: key, kind: kind, saddleBone: saddleBone, feet: SIMD3(0, 0, 0), yaw: 0,
            graph: nil, pose: SkinnedPoseBuffer(), configuration: .synthetic
        )
        start.flightRadius = 400
        return start
    }

    func dismountOffset(of _: ReferenceKey) -> SIMD3<Float> {
        SIMD3(-50, 0, 65)
    }

    func hasRoomToGetOff(at _: SIMD3<Float>) -> Bool {
        hasRoom
    }

    func lockCandidates() -> [ReferenceKey] {
        inRange ?? inView.map { [$0] } ?? []
    }

    func allowsFlyingMountLandingRequests() -> Bool {
        allowsLanding
    }

    func switchCandidates() -> [ReferenceKey] {
        inView.map { [$0, Self.other] } ?? []
    }

    func livingActorFeet(_ key: ReferenceKey) -> SIMD3<Float>? {
        key == Self.enemy ? enemyFeet : (key == Self.other ? otherFeet : nil)
    }

    func mountEngineEvent(_ name: String, from _: ReferenceKey) -> String? {
        vanillaEvents[name]
    }

    func riddenMountMayStartCombat() -> Bool {
        mayFight
    }

    func enemyCandidates() -> [ReferenceKey] {
        enemies.filter { livingActorFeet($0) != nil }
    }
}

@MainActor
struct RiddenDragonTests {
    private static let flat = MountStepWorld(
        sampleGround: { _ in nil },
        collisionQuery: { _ in [] }
    )

    private func seated() -> (MountCoordinator, FakeDragonMountWorld) {
        let world = FakeDragonMountWorld()
        let mounts = MountCoordinator(world: world)
        _ = mounts.mount(FakeDragonMountWorld.dragon)
        _ = mounts.handleRiderEvents(["pairedStop"])
        return (mounts, world)
    }

    @discardableResult
    private func fly(
        _ mounts: MountCoordinator, seconds: Float, input: (inout CameraInput) -> Void = { _ in }
    ) -> [MountCommand] {
        var commands: [MountCommand] = []
        for _ in 0 ..< Int(seconds * 30) {
            var frame = CameraInput(dt: 1.0 / 30)
            input(&frame)
            commands += mounts.advance(
                input: frame, cameraYaw: 0, weaponDrawn: false, world: Self.flat
            )
        }
        return commands
    }

    @Test func theOrdersLockAttackAndLand() {
        var orders = RiddenDragonOrders()
        let unlocked = orders.toggleAttack()
        #expect(!unlocked, "no attack without a lock")
        _ = orders.pressLock { [FakeDragonMountWorld.enemy] }
        let attacks = orders.toggleAttack()
        #expect(attacks && orders.isAttacking)
        let enemy = SIMD3<Float>(0, 2000, 0)
        #expect(orders.goal(home: .zero, target: enemy)
            == .circle(center: enemy, radius: RiddenDragonOrders.attackRadius))
        _ = orders.pressLock { [FakeDragonMountWorld.enemy] }
        #expect(orders.lockedTarget == nil && !orders.isAttacking)
        orders.landingRequested = true
        #expect(orders.goal(home: .zero, target: enemy) == .ground(nil))
    }

    @Test func aSeatedRiderTakesOffAndTheUseKeyOrdersTheLanding() throws {
        let (mounts, world) = seated()
        defer { withExtendedLifetime(world) {} }
        fly(mounts, seconds: 0.1)
        #expect(mounts.drive?.flight?.phase == .takingOff)
        #expect(mounts.drive?.flightSettings.flightRadius == 400)
        fly(mounts, seconds: 6)
        #expect(mounts.drive?.flight?.phase == .cruising)
        #expect((mounts.drive?.transform.feet.z ?? 0) > 1000)
        let mount = try #require(mounts.drive?.mount)
        let land = mounts.dismount()
        let cancel = mounts.dismount()
        let tooSoon = mounts.dismount()
        #expect(land == [
            .notify(mounts.settings.landingMessage), .sayLine(mount, RiddenDragonLine.land)
        ])
        #expect(cancel == [
            .notify(mounts.settings.cancelLandingMessage),
            .sayLine(mount, RiddenDragonLine.cancelLand)
        ])
        #expect(tooSoon.isEmpty, "calling a landing off starts the 3 s land timer")
        fly(mounts, seconds: 3.1)
        let again = mounts.dismount()
        #expect(again.first == .notify(mounts.settings.landingMessage))
        world.hasRoom = false
        let landing = fly(mounts, seconds: 40)
        #expect(
            landing.contains(.raiseOnPlayer(MountKind.dragon.events.riderExit)),
            "the landing is the start of the dismount, and its place is not tested again"
        )
        #expect(!mounts.isActive)
    }

    /// The land order tests the place beside the dragon in the air, and a blocked one drops it.
    @Test func aBlockedPlaceDropsTheLandOrder() {
        let (mounts, world) = seated()
        fly(mounts, seconds: 6)
        world.hasRoom = false
        #expect(mounts.dismount() == [.refuseDismount])
        #expect(!mounts.dragonOrders.landingRequested)
        world.hasRoom = true
        #expect(mounts.dismount().first == .notify(mounts.settings.landingMessage))
    }

    @Test func aScriptCanRefuseTheLandingOrder() {
        let (mounts, world) = seated()
        world.allowsLanding = false
        fly(mounts, seconds: 6)
        #expect(mounts.dismount() == [.notify(mounts.settings.cannotLandMessage)])
        #expect(!mounts.dragonOrders.landingRequested)
        world.allowsLanding = true
        #expect(mounts.dismount().first == .notify(mounts.settings.landingMessage))
    }

    @Test func jumpLocksAndASneakChangeAttacksWithBreath() {
        let (mounts, world) = seated()
        world.inView = FakeDragonMountWorld.enemy
        fly(mounts, seconds: 6)
        fly(mounts, seconds: 1.0 / 30) { $0.jump = true }
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.enemy)
        fly(mounts, seconds: 1.0 / 30) { $0.sneak = true }
        #expect(mounts.dragonOrders.isAttacking)
        let commands = fly(mounts, seconds: 10) { $0.sneak = true }
        #expect(commands.contains(.dragonBreath(
            FakeDragonMountWorld.dragon,
            at: FakeDragonMountWorld.enemy
        )))
        world.enemyFeet = nil
        fly(mounts, seconds: 1.0 / 30) { $0.sneak = true }
        #expect(mounts.dragonOrders.lockedTarget == nil, "a dead target unlocks")
    }

    @Test func theGateRefusesTheAttackOrder() {
        let (mounts, world) = seated()
        world.inView = FakeDragonMountWorld.enemy
        world.mayFight = false
        fly(mounts, seconds: 6)
        fly(mounts, seconds: 1.0 / 30) { $0.jump = true }
        fly(mounts, seconds: 1.0 / 30) { $0.sneak = true }
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.enemy)
        #expect(!mounts.dragonOrders.isAttacking, "a refused mount starts no fight")
    }

    @Test func aFightGoesOnToTheNextEnemy() {
        let (mounts, world) = seated()
        world.otherFeet = SIMD3(500, 2000, 0)
        world.enemies = [FakeDragonMountWorld.enemy, FakeDragonMountWorld.other]
        fly(mounts, seconds: 1.0 / 30)
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.enemy)
        #expect(mounts.dragonOrders.isAttacking, "the dragon starts its own fight")
        world.enemyFeet = nil
        fly(mounts, seconds: 1.0 / 30)
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.other)
        #expect(mounts.dragonOrders.isAttacking)
    }

    @Test func withoutTheGateTheDragonFightsNobodyOnItsOwn() {
        let (mounts, world) = seated()
        world.mayFight = false
        world.enemies = [FakeDragonMountWorld.enemy]
        fly(mounts, seconds: 1.0 / 30)
        #expect(mounts.dragonOrders.lockedTarget == nil)
    }

    @Test func withTheToggleOffTheLockHoldsOnlyWhileJumpIsHeld() {
        let (mounts, world) = seated()
        mounts.lockIsToggle = false
        world.inView = FakeDragonMountWorld.enemy
        fly(mounts, seconds: 6)
        fly(mounts, seconds: 1.0 / 30) {
            $0.jump = true
            $0.jumpHeld = true
        }
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.enemy)
        fly(mounts, seconds: 1) { $0.jumpHeld = true }
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.enemy)
        fly(mounts, seconds: 1.0 / 30)
        #expect(mounts.dragonOrders.lockedTarget == nil, "the lock ends when Jump comes up")
    }

    @Test func aHeldLockDoesNotFlipOnASecondPressAndNeedsATargetInView() {
        var orders = RiddenDragonOrders()
        let enemy = [FakeDragonMountWorld.enemy]
        let found = orders.takeLockButton((true, true), isToggle: false) { [] }
        #expect(!found && orders.lockedTarget == nil)
        _ = orders.takeLockButton((true, true), isToggle: false) { enemy }
        _ = orders.takeLockButton((true, true), isToggle: false) { enemy }
        #expect(orders.lockedTarget == FakeDragonMountWorld.enemy)
        _ = orders.takeLockButton((false, false), isToggle: true) { [] }
        #expect(orders.lockedTarget == FakeDragonMountWorld.enemy, "a toggled lock stays")
        let unlocked = orders.takeLockButton((true, false), isToggle: true) { enemy }
        #expect(unlocked && orders.lockedTarget == nil && orders.lockCandidates.isEmpty)
    }

    @Test func aDroppedTargetPassesTheLockToTheNextCandidateAndWraps() {
        let keys = (1 ... 3).map { ReferenceKey.generated(UInt64(300 + $0)) }
        var orders = RiddenDragonOrders()
        _ = orders.pressLock { keys }
        #expect(orders.lockedTarget == keys[0] && orders.lockCandidates == keys)
        _ = orders.toggleAttack()
        orders.passLock { $0 == keys[2] }
        #expect(orders.lockedTarget == keys[2], "the dead second candidate is passed over")
        #expect(!orders.isAttacking && orders.lockCandidates == [keys[1], keys[2]])
        orders.passLock { $0 == keys[1] }
        #expect(orders.lockedTarget == keys[1], "the list wraps round")
        orders.passLock { _ in false }
        #expect(orders.lockedTarget == nil && orders.lockCandidates.isEmpty)
    }

    @Test func aPressWithNoActorInRangeShowsTheNotification() {
        let (mounts, world) = seated()
        world.inRange = []
        fly(mounts, seconds: 6)
        let commands = fly(mounts, seconds: 1.0 / 30) { $0.jump = true }
        #expect(commands.contains(.notify(mounts.settings.noLockTargetMessage)))
        #expect(mounts.dragonOrders.lockedTarget == nil)
    }

    @Test func theLockMovesToTheNextActorWhenItsTargetDies() {
        let (mounts, world) = seated()
        world.inRange = [FakeDragonMountWorld.enemy, FakeDragonMountWorld.other]
        world.otherFeet = SIMD3(500, 0, 0)
        fly(mounts, seconds: 6)
        fly(mounts, seconds: 1.0 / 30) { $0.jump = true }
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.enemy)
        world.enemyFeet = nil
        fly(mounts, seconds: 1.0 / 30)
        #expect(mounts.dragonOrders.lockedTarget == FakeDragonMountWorld.other)
    }

    @Test func aDragonRiderShoutsAndCastsButSwingsNoWeapon() {
        var input = CameraInput(dt: 0.1)
        input.shout = true
        input.attack = true
        input.jump = true
        let spell = MountRules.riderInput(input, rightHandType: 9, kind: .dragon)
        #expect(spell.shout && spell.attack && !spell.jump)
        #expect(!MountRules.riderInput(input, rightHandType: 1, kind: .dragon).attack)
        #expect(!MountRules.riderInput(input, rightHandType: 1).shout)
    }

    @Test func theBreathInhalesThenExhalesThenCastsOnTheClipEvent() {
        var orders = RiddenDragonOrders()
        _ = orders.pressLock { [FakeDragonMountWorld.enemy] }
        _ = orders.toggleAttack()
        let ahead = SIMD3<Float>(2000, 0, 0)
        let behind = SIMD3<Float>(-2000, 0, 0)
        func step(_ target: SIMD3<Float>, fired: Bool = false, _ delta: Float = 0.1)
            -> RiddenDragonBreathStep?
        {
            orders.advanceBreath(
                from: (.zero, 0), at: target, fired: fired, deltaTime: delta
            )
        }
        #expect(step(behind) == nil, "the target must be ahead")
        #expect(step(ahead) == .inhale)
        #expect(step(ahead, 0.5) == nil)
        #expect(step(ahead, 0.5) == .exhale)
        #expect(step(ahead) == nil)
        #expect(step(ahead, fired: true) == .fire)
        #expect(orders.breathCooldown == RiddenDragonOrders.breathInterval)
        #expect(step(ahead) == nil, "the breath recovers")
    }

    @Test func switchTargetCyclesTheActorsInViewAndCallsTheAttackOff() {
        var orders = RiddenDragonOrders()
        let first = ReferenceKey.generated(1)
        let second = ReferenceKey.generated(2)
        let none = orders.switchTarget(among: [], forward: true)
        let switched = orders.switchTarget(among: [first, second], forward: true)
        #expect(!none && switched)
        #expect(orders.lockedTarget == first && orders.switchedTarget == first)
        _ = orders.toggleAttack()
        _ = orders.switchTarget(among: [first, second], forward: true)
        #expect(orders.lockedTarget == second && !orders.isAttacking)
        _ = orders.switchTarget(among: [first, second], forward: true)
        #expect(orders.lockedTarget == first, "it wraps round")
        _ = orders.switchTarget(among: [first, second], forward: false)
        #expect(orders.lockedTarget == second)
    }
}

extension RiddenDragonTests {
    @Test func theHotkeysSwitchOnlyWhileRidingADragon() {
        let world = FakeDragonMountWorld()
        let idle = MountCoordinator(world: world)
        #expect(!idle.switchDragonTarget(forward: true))
        let (mounts, seatedWorld) = seated()
        seatedWorld.inView = FakeDragonMountWorld.enemy
        #expect(mounts.switchDragonTarget(forward: true))
        #expect(mounts.dragonOrders.switchedTarget == FakeDragonMountWorld.enemy)
        #expect(mounts.switchDragonTarget(forward: true))
        #expect(mounts.dragonOrders.switchedTarget == FakeDragonMountWorld.other)
    }
}

extension RiddenDragonTests {
    /// A dragon in the air passes a border region; one on the ground is put back.
    @Test func aBorderHoldsOnlyADragonOnTheGround() {
        let (mounts, world) = seated()
        defer { withExtendedLifetime(world) {} }
        var tested: [Bool] = []
        var step = Self.flat
        step.heldPlace = { feet, isSupported in
            tested.append(isSupported)
            return SIMD3(50, 60, feet.z)
        }
        let drive = mounts.drive
        _ = drive?.fly(toward: .ground(nil), deltaTime: 1.0 / 30, world: step)
        #expect(tested == [true])
        #expect(drive.map { SIMD2($0.transform.feet.x, $0.transform.feet.y) } == SIMD2(50, 60))
        fly(mounts, seconds: 6)
        _ = drive?.fly(toward: .ground(nil), deltaTime: 1.0 / 30, world: step)
        #expect(tested == [true])
    }

    /// A world-map travel while the dragon flies: it flies to the marker, says it arrived,
    /// and then circles it as its home.
    @Test func aFlyingDragonFliesToAMapMarkerAndSaysItArrived() {
        #expect(!MountCoordinator(world: FakeDragonMountWorld()).flyToMarker(.zero))
        let (mounts, world) = seated()
        defer { withExtendedLifetime(world) {} }
        fly(mounts, seconds: 6)
        let marker = SIMD3<Float>(3000, 0, 0)
        #expect(mounts.flyToMarker(marker))
        let commands = fly(mounts, seconds: 10)
        let dragon = FakeDragonMountWorld.dragon
        #expect(commands.contains(.endMountCombat(dragon)))
        #expect(commands.contains(.sayLine(dragon, RiddenDragonLine.destinationReached)))
        #expect(mounts.dragonOrders.travel == nil)
        #expect(mounts.dragonOrders.home == marker)
    }

    /// A sneak change ends a trip; once the dragon attacks, a second one calls it off.
    @Test func anAttackOrderEndsATripAndASecondOneCallsItOff() {
        let (mounts, world) = seated()
        world.inView = FakeDragonMountWorld.enemy
        fly(mounts, seconds: 6)
        #expect(mounts.flyToMarker(SIMD3(9000, 0, 0)))
        fly(mounts, seconds: 1.0 / 30)
        fly(mounts, seconds: 1.0 / 30) { $0.sneak = true }
        #expect(!mounts.dragonOrders.isFastTravelling)
        // Each change of the sneak key is an order, so it stays held while jump locks.
        fly(mounts, seconds: 1.0 / 30) {
            $0.jump = true
            $0.sneak = true
        }
        let accepted = fly(mounts, seconds: 1.0 / 30)
        #expect(accepted.contains(.sayLine(
            FakeDragonMountWorld.dragon,
            RiddenDragonLine.acceptTarget
        )))
        #expect(mounts.dragonOrders.isAttacking)
        fly(mounts, seconds: 1.0 / 30) { $0.sneak = true }
        #expect(!mounts.dragonOrders.isAttacking)
    }
}

extension RiddenDragonTests {
    /// The breath casts on the graph event the response files map to the vanilla one.
    @Test func aRenamedGraphEventCastsTheBreath() throws {
        let (mounts, world) = seated()
        world.enemies = [FakeDragonMountWorld.enemy]
        world.vanillaEvents = ["MyBreath": DragonFlightGraphNames.breathFire]
        let queue = try #require(mounts.drive?.bridge.graphEvents)
        let breath = MountCommand.dragonBreath(
            FakeDragonMountWorld.dragon, at: FakeDragonMountWorld.enemy
        )
        for _ in 0 ..< 600 where !mounts.dragonOrders.breath.isExhaling {
            fly(mounts, seconds: 1.0 / 30)
        }
        #expect(mounts.dragonOrders.breath.isExhaling)
        queue.enqueue([], unbound: ["OtherEvent"])
        #expect(!fly(mounts, seconds: 1.0 / 30).contains(breath))
        queue.enqueue([], unbound: ["MyBreath"])
        #expect(fly(mounts, seconds: 1.0 / 30).contains(breath))
    }
}

nonisolated extension DragonBreathPhase {
    fileprivate var isExhaling: Bool {
        if case .exhaling = self { true } else { false }
    }
}
