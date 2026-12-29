// The stored detection record of two NPCs: asked for, answered, and forgotten.

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct PerceptionActorRecordsTests {
    private let watcher = PerceptionFixture.guardKey
    private let other = PerceptionFixture.secondGuardKey
    private let world: FakePerceptionWorld
    private let runtime: PerceptionRuntime

    init() {
        world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(key: watcher)],
            targets: [PerceptionTarget(key: other, feet: SIMD3(200, 0, 0), gait: .walk)]
        )
        runtime = PerceptionRuntime(settings: .synthetic, world: world)
    }

    private func advance(seconds: Float) {
        for _ in 0 ..< Int(seconds / PerceptionRuntime.fixedStepSeconds) {
            runtime.advance(by: PerceptionRuntime.fixedStepSeconds)
        }
    }

    @Test func aFirstQuestionAnswersNoAndAsksForACheck() {
        advance(seconds: 1)
        #expect(world.lineOfSightQueries.isEmpty, "nothing asked about the pair")
        #expect(!runtime.detects(other, by: watcher))
        #expect(runtime.askedActorPairs == [DetectionPairKey(observer: watcher, target: other)])
        advance(seconds: 0.5)
        #expect(runtime.detects(other, by: watcher))
        #expect(runtime.notices(other, by: watcher))
        #expect(!runtime.notices(watcher, by: other), "no record of that pair")
        #expect(runtime.askedActorPairs == [DetectionPairKey(observer: other, target: watcher)])
    }

    /// An actor that attacks on sight asks this about the player.
    @Test func aCheckOfThePlayerAnswersToo() {
        #expect(!runtime.notices(.player, by: watcher))
        world.targets = [PerceptionTarget(key: .player, feet: SIMD3(200, 0, 0), gait: .walk)]
        advance(seconds: 0.5)
        #expect(runtime.notices(.player, by: watcher))
        #expect(runtime.detects(.player, by: watcher))
        #expect(runtime.hasFreshCheck(of: .player, by: watcher))
        #expect(runtime.secondsSinceDetected(.player, by: watcher) == 0)
    }

    @Test func aRecordOlderThanTwoSecondsAnswersNothing() {
        _ = runtime.detects(other, by: watcher)
        advance(seconds: 0.5)
        #expect(runtime.detects(other, by: watcher))
        advance(seconds: 2.5)
        #expect(!runtime.detects(other, by: watcher))
    }

    /// A record past half its life still answers, and asks for the next check.
    @Test func anAgeingRecordAsksForItsNextCheck() {
        _ = runtime.detects(other, by: watcher)
        advance(seconds: 0.5)
        advance(seconds: 1)
        #expect(runtime.detects(other, by: watcher))
        #expect(!runtime.askedActorPairs.isEmpty)
    }

    @Test func aQuestionAboutAnActorThatLeftIsDropped() {
        world.targets = []
        _ = runtime.detects(other, by: watcher)
        advance(seconds: 2.5)
        #expect(runtime.askedActorPairs.isEmpty)
    }

    @Test func theTimeSinceTheLastDetectionNeedsACheckThatRan() {
        #expect(runtime.secondsSinceDetected(other, by: watcher) == nil)
        advance(seconds: 0.5)
        #expect(runtime.secondsSinceDetected(other, by: watcher) == 0)

        world.targets = [PerceptionTarget(key: other, feet: SIMD3(100_000, 0, 0))]
        advance(seconds: 1.5)
        _ = runtime.secondsSinceDetected(other, by: watcher)
        advance(seconds: 0.5)
        let lost = runtime.secondsSinceDetected(other, by: watcher) ?? 0
        #expect(lost > 1 && lost < 3)
    }

    @Test func anActorNeverSeenWasNotDetectedLately() {
        world.targets = [PerceptionTarget(key: other, feet: SIMD3(100_000, 0, 0))]
        _ = runtime.secondsSinceDetected(other, by: watcher)
        advance(seconds: 0.5)
        #expect(runtime.secondsSinceDetected(other, by: watcher) == .infinity)
    }

    /// No pass checks what the player detects, so the answer lasts as long as a record.
    @Test func aRevealToThePlayerAnswersForTwoSeconds() {
        advance(seconds: 0.5)
        #expect(runtime.resolution().pair(observer: .player, target: watcher) == nil)
        runtime.reveal(watcher, to: .player)
        #expect(runtime.detects(watcher, by: .player))
        #expect(runtime.resolution().pair(observer: .player, target: watcher)?.isDetected == true)
        advance(seconds: 1.5)
        #expect(runtime.resolution().pair(observer: .player, target: watcher)?.isDetected == true)
        advance(seconds: 1)
        #expect(runtime.resolution().pair(observer: .player, target: watcher) == nil)
        #expect(!runtime.detects(watcher, by: .player))
    }
}
