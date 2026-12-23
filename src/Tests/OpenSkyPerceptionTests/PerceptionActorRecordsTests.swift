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
}
