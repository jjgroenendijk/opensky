// The pair order is kept while the same actors stay. Positions still refresh
// every frame, and an actor that arrives or leaves rebuilds the order.

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
extension PerceptionRuntimeTests {
    @Test func aTargetThatMovesBehindAWallReadsTheNewPosition() {
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer(feet: SIMD3(0, 0, 0))],
            targets: [PerceptionFixture.target(feet: SIMD3(100, 0, 0))],
            blocked: PerceptionFixture.wall(atX: 200)
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 30)
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player).hasLineOfSight)

        world.targets = [PerceptionFixture.target(feet: SIMD3(400, 0, 0))]
        advance(runtime, steps: 60)
        let pair = runtime.state(observer: PerceptionFixture.guardKey, target: .player)
        #expect(!pair.hasLineOfSight)
        #expect(abs(pair.distance - 400) < 1)
    }

    /// 20 observers fill more than one slice of 10 pairs, so the last one waits its turn
    /// unless it is asked.
    @Test func anAskedObserverIsCheckedInTheNextStep() {
        let keys = (1 ... 20).map {
            ReferenceKey.plugin(name: "perception.esm", objectID: UInt32($0))
        }
        let world = FakePerceptionWorld(
            observers: keys.map { PerceptionFixture.observer(key: $0) },
            targets: [PerceptionFixture.target(feet: SIMD3(100, 0, 0))]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        runtime.detectAgain(keys[19])
        advance(runtime, steps: 1)
        #expect(runtime.pairs.count == 11)
        #expect(runtime.pairs.keys.contains { $0.observer == keys[19] })

        let before = runtime.lineOfSightQueryCount
        for key in keys {
            runtime.detectAgain(key)
        }
        advance(runtime, steps: 1)
        #expect(runtime.lineOfSightQueryCount - before == 20)
    }

    @Test func anArrivingObserverGetsAPairAndALeavingOneLosesIt() {
        let first = PerceptionFixture.observer(feet: SIMD3(0, 0, 0))
        let second = PerceptionFixture.observer(
            key: PerceptionFixture.secondGuardKey, feet: SIMD3(0, 50, 0), name: "Second"
        )
        let world = FakePerceptionWorld(
            observers: [first],
            targets: [PerceptionFixture.target(feet: SIMD3(100, 0, 0))]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 30)
        #expect(Set(runtime.pairs.keys.map(\.observer)) == [PerceptionFixture.guardKey])

        world.observers = [first, second]
        advance(runtime, steps: 30)
        #expect(
            Set(runtime.pairs.keys.map(\.observer))
                == [PerceptionFixture.guardKey, PerceptionFixture.secondGuardKey]
        )

        world.observers = [second]
        advance(runtime, steps: 30)
        #expect(Set(runtime.pairs.keys.map(\.observer)) == [PerceptionFixture.secondGuardKey])
    }
}

@MainActor
extension PerceptionRuntimeTests {
    /// An NPC target is tracked only by the observer the world names for it.
    @Test func anNPCTargetIsTrackedOnlyForTheAskedPair() {
        let bandit = ReferenceKey.plugin(name: "perception.esm", objectID: 3)
        let first = PerceptionFixture.observer(feet: SIMD3(0, 0, 0))
        let second = PerceptionFixture.observer(
            key: PerceptionFixture.secondGuardKey, feet: SIMD3(0, 50, 0), name: "Second"
        )
        let world = FakePerceptionWorld(
            observers: [first, second],
            targets: [
                PerceptionFixture.target(feet: SIMD3(100, 0, 0)),
                PerceptionTarget(key: bandit, feet: SIMD3(150, 0, 0), name: "Bandit")
            ]
        )
        let runtime = PerceptionRuntime(settings: settings, world: world)
        advance(runtime, steps: 30)
        #expect(!runtime.pairs.keys.contains { $0.target == bandit })

        world.actorPairs = [DetectionPairKey(observer: PerceptionFixture.guardKey, target: bandit)]
        advance(runtime, steps: 30)
        #expect(runtime.pairs.keys.filter { $0.target == bandit }.map(\.observer)
            == [PerceptionFixture.guardKey])
        #expect(runtime.pairs.keys.count { $0.target == .player } == 2)
    }
}
