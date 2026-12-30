// The sneak eye and the Sneak training of the player.
// See docs/skyrim/ui/hud.md#the-sneak-eye and docs/skyrim/ai/detection.md#sneak-training.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd
import Testing

struct SneakEyeTests {
    /// The values the eye shows on its way, without the one it starts at.
    private static func path(from start: Int, to end: Int)
        -> (values: [Int], last: SneakEye.Arrival?)
    {
        var eye = SneakEye()
        var arrival = eye.advance(toward: start)
        var values: [Int] = []
        while eye.shown != end {
            arrival = eye.advance(toward: end)
            values.append(eye.shown ?? -1)
        }
        return (values, arrival)
    }

    @Test func eachFrameMovesTheEyeByAWholeShareOfTheWay() {
        let opening = Self.path(from: 0, to: 100)
        #expect(opening.values.prefix(4) == [30, 51, 65, 75])
        #expect(opening.last == .detected)
        let closing = Self.path(from: 100, to: 0)
        #expect(closing.values.count == 12)
        #expect(closing.last == .hidden)
        #expect(Self.path(from: 0, to: 60).last == nil)
    }

    /// An eye that starts to show jumps to its target and tells nothing.
    @Test func theEyeStartsAtItsTarget() {
        var eye = SneakEye()
        let atStart = eye.advance(toward: 100)
        #expect(atStart == nil)
        #expect(eye.shown == 100)
        let atEnd = eye.advance(toward: nil)
        #expect(atEnd == nil)
        #expect(eye.shown == nil)
        let again = eye.advance(toward: 0)
        #expect(again == nil)
        #expect(eye.shown == 0)
        let still = eye.advance(toward: 0)
        #expect(still == nil)
    }
}

@MainActor
struct SneakTrainingTests {
    private static let inView = SIMD3<Float>(2200, 0, 0)

    private static func runtime(
        feet: SIMD3<Float> = inView, gait: LocomotionGait? = .sneak, isSneaking: Bool = true,
        inCombat: Bool = false, offMeter: Bool = false
    ) -> (PerceptionRuntime, FakePerceptionWorld) {
        var observer = PerceptionFixture.observer()
        observer.isAggressive = inCombat
        observer.isOffStealthMeter = offMeter
        var player = PerceptionFixture.target(feet: feet, gait: gait, isSneaking: isSneaking)
        player.isInCombat = inCombat
        let world = FakePerceptionWorld(observers: [observer], targets: [player])
        return (PerceptionRuntime(settings: .synthetic, world: world), world)
    }

    /// The uses of one second.
    private static func uses(_ runtime: PerceptionRuntime) -> Float {
        (0 ..< 60).reduce(0) { sum, _ in
            let steps = runtime.advance(by: PerceptionRuntime.fixedStepSeconds)
            return sum + runtime.advanceSneakEye(
                seconds: Float(steps) * PerceptionRuntime.fixedStepSeconds
            )
        }
    }

    @Test func movingUnseenInTheViewOfAnActorTrains() {
        let (runtime, world) = Self.runtime()
        #expect(abs(Self.uses(runtime) - 0.625) < 0.02)
        #expect(runtime.sneakEye.shown == 0)
        withExtendedLifetime(world) {}
    }

    /// Standing still, standing up, behind the back, and with a teammate as the only watcher.
    @Test func withoutARiskNothingTrains() {
        let cases = [
            Self.runtime(gait: nil), Self.runtime(isSneaking: false),
            Self.runtime(feet: SIMD3(-300, 0, 0)), Self.runtime(offMeter: true)
        ]
        for (runtime, world) in cases {
            #expect(Self.uses(runtime) == 0)
            withExtendedLifetime(world) {}
        }
        #expect(cases[1].0.sneakEye.shown == nil)
    }

    /// A detected player opens the eye and trains nothing.
    @Test func aDetectionOpensTheEye() {
        let (runtime, world) = Self.runtime(feet: SIMD3(60, 0, 0))
        #expect(Self.uses(runtime) == 0)
        #expect(runtime.sneakEye.shown == SneakEye.open)
        let (alone, friend) = Self.runtime(feet: SIMD3(60, 0, 0), offMeter: true)
        #expect(Self.uses(alone) == 0)
        #expect(alone.sneakEye.shown == 0)
        withExtendedLifetime((world, friend)) {}
    }

    /// In combat the stealth points move the eye, a still player trains, and closing it fully gives
    /// 2.5 uses.
    @Test func inCombatTheStealthPointsDecide() {
        let (runtime, world) = Self.runtime(
            feet: SIMD3(-2200, 0, 0), gait: nil, inCombat: true
        )
        world.groups = [PerceptionGroup(
            id: 1, members: [PerceptionFixture.guardKey], targets: [.player]
        )]
        var worn = StealthPointPool()
        worn.cap(at: 40.5)
        worn.holdRefill(for: 100)
        runtime.pools[CombatRecordKey(group: 1, target: .player)] = worn
        #expect(abs(Self.uses(runtime) - 0.625) < 0.02)
        #expect(runtime.sneakEye.shown == 60)
        runtime.pools[CombatRecordKey(group: 1, target: .player)] = StealthPointPool()
        #expect(abs(Self.uses(runtime) - 2.5) < 0.02)
        #expect(runtime.sneakEye.shown == 0)
        withExtendedLifetime(world) {}
    }

    @Test func theCoordinatorReportsTheUsesOfThePlayer() {
        let session = SneakSession()
        let coordinator = PerceptionCoordinator(world: session, settings: .synthetic)
        let commands = (0 ..< 5).flatMap { _ in
            coordinator.advance(by: PerceptionRuntime.fixedStepSeconds)
        }
        #expect(!commands.isEmpty)
        let isPlayers = commands.allSatisfy {
            if case .reportSneakSkillUse(_, by: .player) = $0 { true } else { false }
        }
        #expect(isPlayers)
    }

    /// One guard that sees the place of a far sneaking player.
    private final class SneakSession: PerceptionSessionWorld {
        func perceptionCandidates() -> [PerceptionCandidate] {
            [PerceptionCandidate(
                observer: PerceptionFixture.observer(),
                isDead: false, isHostile: true, isEngaged: false, hasPackage: false
            )]
        }

        func perceptionTargets() -> [PerceptionTarget] {
            [PerceptionFixture.target(
                feet: SneakTrainingTests.inView, gait: .sneak, isSneaking: true
            )]
        }

        func perceptionHasLineOfSight(from _: SIMD3<Float>, to _: SIMD3<Float>) -> Bool {
            true
        }
    }
}
