// The perception pass end to end: the wall, the
// cone, the value of each check, how long a lost target is remembered, the caps and
// the overlay.
//
// The acceptance gate for 16.6 is exactly these behaviours over synthetic
// geometry, so each `@Test` below names one of its clauses.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct PerceptionRuntimeTests {
    /// Internal rather than private: `private` is per file, and the surface
    /// half of these tests lives in `PerceptionRuntimeSurfaceTests`.
    let settings = DetectionSettings.synthetic

    /// Advances `runtime` by whole fixed steps.
    func advance(_ runtime: PerceptionRuntime, steps: Int) {
        for _ in 0 ..< steps {
            runtime.advance(by: PerceptionRuntime.fixedStepSeconds)
        }
    }

    // MARK: - Sight

    @Test func aTargetBehindAWallIsNotSeen() {
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0))],
            targets: [PerceptionFixture.target(feet: SIMD3(400, 0, 0))],
            blocked: PerceptionFixture.wall(atX: 200)
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 300)

        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(!pair.hasLineOfSight)
        #expect(pair.isInViewCone)
        #expect(pair.breakdown.visualFactor == 0)
        #expect(pair.state == .unaware)
        #expect(pair.breakdown.value < 0)
        // The same pose without the wall is detected outright, so the wall is
        // what made the difference rather than the distance.
        world.blocked = { _, _ in false }
        advance(runtime, steps: 300)
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player)
            .state == .detected)
    }

    @Test func aTargetOutsideTheConeIsNotSeenButCanStillBeHeard() {
        // The observer faces +X; the target stands behind it on -X.
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0), facing: 0)],
            targets: [PerceptionFixture.target(feet: SIMD3(-300, 0, 0), gait: .sprint)]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 60)

        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(!pair.isInViewCone)
        #expect(pair.hasLineOfSight)
        #expect(pair.breakdown.visualFactor == 0)
        // Sprinting behind a guard's back is loud enough to notice without sight.
        #expect(pair.breakdown.soundFactor > 0)
        #expect(pair.state != .unaware)
    }

    @Test func theConeIsAYawWedgeAboutTheObserverFacing() {
        let observer = PerceptionFixture.observer(feet: SIMD3(0, 0, 0), facing: 0)
        let cosine = settings.viewConeCosine
        func inCone(_ position: SIMD3<Float>) -> Bool {
            PerceptionSight.isInViewCone(
                observer: observer,
                target: PerceptionFixture.target(feet: position),
                cosine: cosine
            )
        }
        #expect(inCone(SIMD3(100, 0, 0)))
        #expect(inCone(SIMD3(100, 100, 0)))
        #expect(!inCone(SIMD3(-100, 0, 0)))
        #expect(!inCone(SIMD3(-100, 100, 0)))
        // Directly above counts as inside: it has no horizontal direction to be
        // outside in.
        #expect(inCone(SIMD3(0, 0, 200)))
    }

    // MARK: - Values and memory

    @Test func sneakingLowersTheValueOfTheSamePlace() {
        func value(sneaking: Bool) -> Float {
            let world = FakePerceptionWorld(
                observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0))],
                targets: [PerceptionFixture.target(
                    feet: SIMD3(300, 0, 0),
                    gait: sneaking ? .sneak : .walk,
                    isSneaking: sneaking
                )]
            )
            let runtime = PerceptionRuntime(settings: settings, world: world)
            advance(runtime, steps: 1)
            return runtime.state(observer: PerceptionFixture.guardKey, target: .player)
                .breakdown.value
        }
        let standing = value(sneaking: false)
        let sneaking = value(sneaking: true)
        #expect(standing > 0)
        #expect(sneaking > 0)
        #expect(sneaking < standing)
    }

    /// The first check with a value above 0 detects the target, and the first one below 0
    /// ends that. The place it was last seen stays for 30 seconds.
    @Test func aVanishedTargetIsLostAtOnceAndRememberedForThirtySeconds() {
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0))],
            targets: [PerceptionFixture.target(feet: SIMD3(200, 0, 0))]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        func pair() -> DetectionPairState {
            runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        }
        #expect(pair().breakdown.value == -1000)
        advance(runtime, steps: 1)
        #expect(pair().isDetected)
        #expect(pair().state == .detected)

        world.targets = [PerceptionFixture.target(feet: SIMD3(99999, 0, 0), gait: nil)]
        advance(runtime, steps: 60)
        #expect(pair().state == .unaware)
        #expect(pair().lastKnownPosition == SIMD3(200, 0, 0))
        advance(runtime, steps: 60 * 28)
        #expect(pair().lastKnownPosition == SIMD3(200, 0, 0))
        #expect(pair().secondsSinceDetected < 30)
        advance(runtime, steps: 61)
        #expect(pair().lastKnownPosition == nil)
        #expect(pair().secondsSinceDetected == .infinity)
    }

    /// The clock starts when the observer loses its target.
    @Test func aLostTargetKeepsTheTimeSinceItWasDetected() {
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0))],
            targets: [PerceptionFixture.target(feet: SIMD3(200, 0, 0))]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        func since() -> Float {
            runtime.state(observer: PerceptionFixture.guardKey, target: .player)
                .secondsSinceDetected
        }
        #expect(since() == .infinity)
        advance(runtime, steps: 300)
        #expect(since() == 0)
        world.targets = [PerceptionFixture.target(feet: SIMD3(99999, 0, 0), gait: nil)]
        advance(runtime, steps: 60)
        #expect(since() > 0 && since() <= 1.1)
    }

    @Test func anAggressiveObserverKeepsTheTargetThroughTheAlertWait() {
        var observer = PerceptionFixture.observer(feet: SIMD3(0, 0, 0))
        observer.isAggressive = true
        let world = FakePerceptionWorld(
            observers: [observer],
            targets: [PerceptionFixture.target(feet: SIMD3(200, 0, 0))]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 120)
        world.targets = [PerceptionFixture.target(feet: SIMD3(99999, 0, 0), gait: nil)]
        advance(runtime, steps: 240) // 4 s: it sees nothing, but the target stays noticed
        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(!pair.isDetected)
        #expect(pair.state == .detected)
        advance(runtime, steps: 420) // 11 s: the pool refills and the observer searches
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player)
            .state == .unaware)
    }

    @Test func theInvestigatePositionLandsWhereTheTargetWasLastSeen() {
        let seenAt = SIMD3<Float>(600, 120, 0)
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0))],
            targets: [PerceptionFixture.target(feet: seenAt)]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 60)
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player)
            .lastKnownPosition == seenAt)

        // The target ducks behind a wall and keeps moving. The remembered
        // position stays where it was last actually perceived, not where the
        // target now is — which is the whole point of an investigate position.
        world.blocked = PerceptionFixture.wall(atX: 300)
        world.targets = [PerceptionFixture.target(feet: SIMD3(1400, -900, 0), gait: nil)]
        advance(runtime, steps: 60)
        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(pair.lastKnownPosition == seenAt)
        #expect(pair.state == .unaware)
    }

    @Test func theSameInputsProduceTheSameValuesTwice() {
        func run() -> [Float] {
            let world = FakePerceptionWorld(
                observers: [
                    PerceptionFixture.observer(feet: SIMD3(0, 0, 0)),
                    PerceptionFixture.observer(
                        key: PerceptionFixture.secondGuardKey,
                        feet: SIMD3(300, 300, 0),
                        facing: .pi,
                        name: "Second"
                    )
                ],
                targets: [PerceptionFixture.target(feet: SIMD3(700, 40, 0))]
            )
            let runtime = PerceptionRuntime(settings: settings, world: world)
            advance(runtime, steps: 37)
            return runtime.readout().pairs.map(\.detectionValue)
        }
        #expect(run() == run())
    }
}

extension PerceptionRuntimeTests {
    /// The record of the player that observers outside a group share.
    private static let shared = CombatRecordKey(group: nil, target: .player)

    /// A detection event puts an aggressive observer in range in its Alert state, with the
    /// event as the place to search (CK wiki "Category:Detection").
    @Test func aDetectionEventMakesAnAggressiveObserverSuspicious() {
        var observer = PerceptionFixture.observer(feet: SIMD3(0, 0, 0), facing: .pi)
        observer.isAggressive = true
        let world = FakePerceptionWorld(
            observers: [observer],
            targets: [PerceptionFixture.target(
                feet: SIMD3(3000, 0, 0),
                gait: nil,
                isSneaking: true
            )]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 1)
        let impact = SIMD3<Float>(50, 0, 0)
        runtime.noteSoundEvent(owner: .player, level: 50, at: impact)
        advance(runtime, steps: 60)
        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(pair.state == .suspicious)
        #expect(pair.lastKnownPosition == impact)
    }

    /// Without an event, the target's flying arrow near the observer is heard.
    @Test func aFlyingProjectileNearTheObserverIsHeard() {
        var observer = PerceptionFixture.observer(feet: SIMD3(0, 0, 0), facing: .pi)
        observer.isAggressive = true
        var target = PerceptionFixture.target(feet: SIMD3(3000, 0, 0), gait: nil, isSneaking: true)
        let arrow = SIMD3<Float>(60, 0, 0)
        target.projectiles = [arrow]
        let world = FakePerceptionWorld(observers: [observer], targets: [target])
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 2)
        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(pair.state == .suspicious)
        #expect(pair.lastKnownPosition == arrow)
    }

    /// A hostile observer keeps a target it saw while the target stays near, loses it
    /// about 20 s later, and a hit by the target caps its points.
    @Test func aHostileObserverKeepsThenLosesATargetItSaw() {
        var observer = PerceptionFixture.observer(feet: SIMD3(0, 0, 0))
        observer.isAggressive = true
        let world = FakePerceptionWorld(
            observers: [observer], targets: [PerceptionFixture.target(feet: SIMD3(300, 0, 0))]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 120)
        #expect(runtime.tracks[Self.shared]?.phase == .noticed)
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player).state
            == .detected)

        #expect(runtime.clearSightPoint(of: .player, by: PerceptionFixture.guardKey) == .middle)

        // A check without a clear line leaves no point, though the target stays noticed.
        world.blocked = PerceptionFixture.wall(atX: 200)
        world.targets = [PerceptionFixture.target(feet: SIMD3(300, 0, 0), gait: nil)]
        advance(runtime, steps: 60 * 5)
        #expect(runtime.clearSightPoint(of: .player, by: PerceptionFixture.guardKey) == nil)
        let kept = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(kept.state == .detected)
        #expect(kept.lastKnownPosition == SIMD3(300, 0, 0))
        advance(runtime, steps: 60 * 16)
        #expect(runtime.tracks[Self.shared]?.phase == .lost)
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player).state
            != .detected)

        runtime.noteAttack(by: .player, on: PerceptionFixture.guardKey)
        #expect(runtime.pools[Self.shared]?.points ?? 100 <= CombatTargetTrack.hitPointCap)
    }

    /// A revealed target is detected at once, and a hostile observer keeps it
    /// through the shared record although it perceives nothing. `GetDetected` reads the
    /// value, which is below 0 again after the next check.
    @Test func aRevealedTargetStaysDetectedByAHostileObserver() {
        var observer = PerceptionFixture.observer(feet: SIMD3(0, 0, 0))
        observer.isAggressive = true
        let world = FakePerceptionWorld(
            observers: [observer],
            targets: [PerceptionFixture.target(feet: SIMD3(300, 0, 0), gait: nil, isSneaking: true)]
        )
        world.blocked = PerceptionFixture.wall(atX: 200)
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 1)
        #expect(!runtime.state(observer: PerceptionFixture.guardKey, target: .player).isDetected)

        runtime.reveal(.player, to: PerceptionFixture.guardKey)
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player).isDetected)
        advance(runtime, steps: 60 * 5)
        let kept = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(kept.state == .detected)
        #expect(runtime.observersDetecting(.player) == [PerceptionFixture.guardKey])
        #expect(!kept.isDetected)
        #expect(kept.lastKnownPosition == SIMD3(300, 0, 0))
    }

    /// A told observer keeps the value 100 until its next check, a second later or as soon
    /// as it has to look again. An observer that is not hostile then loses the target.
    @Test func aRevealedValueLastsUntilTheNextCheck() {
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0))],
            targets: [PerceptionFixture.target(feet: SIMD3(300, 0, 0), gait: nil, isSneaking: true)]
        )
        world.blocked = PerceptionFixture.wall(atX: 200)
        let runtime = PerceptionRuntime(settings: settings, world: world)
        func pair() -> DetectionPairState {
            runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        }
        advance(runtime, steps: 1)
        runtime.reveal(.player, to: PerceptionFixture.guardKey)
        advance(runtime, steps: 59)
        #expect(pair().breakdown.value == 100)
        #expect(pair().hasLineOfSight)
        #expect(runtime.observersWitnessing(.player) == [PerceptionFixture.guardKey])
        advance(runtime, steps: 1)
        #expect(!pair().isDetected)
        #expect(runtime.observersWitnessing(.player).isEmpty)

        runtime.reveal(.player, to: PerceptionFixture.guardKey)
        runtime.detectAgain(PerceptionFixture.guardKey)
        advance(runtime, steps: 1)
        #expect(!pair().isDetected)
    }

    /// `GetDetected` reads the value alone, while combat waits for the stealth points: a
    /// sneaking target needs a value above 70, or its points used up.
    @Test func aggressiveObserversWaitForTheStealthPointsAndConditionsDoNot() {
        var observer = PerceptionFixture.observer(feet: SIMD3(0, 0, 0))
        observer.isAggressive = true
        let world = FakePerceptionWorld(
            observers: [observer],
            targets: [PerceptionFixture.target(feet: SIMD3(300, 0, 0), gait: nil, isSneaking: true)]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 1)
        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(pair.isDetected)
        #expect(pair.state == .suspicious)
        #expect(runtime.observersDetecting(.player).isEmpty)
        let resolved = runtime.resolution()
            .pair(observer: PerceptionFixture.guardKey, target: .player)
        #expect(resolved?.isDetected == true)
        advance(runtime, steps: 60 * 3)
        #expect(runtime.observersDetecting(.player) == [PerceptionFixture.guardKey])
    }
}
