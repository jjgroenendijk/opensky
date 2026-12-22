// The perception shell over a fake session: which resident actors observe,
// and what the readout reads before and after the pass is wired.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
private final class FakePerceptionSessionWorld: PerceptionSessionWorld {
    var candidates: [PerceptionCandidate] = []
    var targets: [PerceptionTarget] = []

    func perceptionCandidates() -> [PerceptionCandidate] {
        candidates
    }

    func perceptionTargets() -> [PerceptionTarget] {
        targets
    }

    func perceptionHasLineOfSight(from _: SIMD3<Float>, to _: SIMD3<Float>) -> Bool {
        true
    }
}

@MainActor
struct PerceptionCoordinatorTests {
    private static func candidate(
        _ objectID: UInt32,
        isDead: Bool = false,
        isHostile: Bool = false,
        isEngaged: Bool = false,
        hasPackage: Bool = false
    ) -> PerceptionCandidate {
        PerceptionCandidate(
            observer: PerceptionFixture.observer(
                key: .plugin(name: "perception.esm", objectID: objectID)
            ),
            isDead: isDead,
            isHostile: isHostile,
            isEngaged: isEngaged,
            hasPackage: hasPackage
        )
    }

    @Test func onlyLivingActorsTheAIDrivesObserve() {
        let observers = PerceptionCore.observers(from: [
            Self.candidate(1, isHostile: true),
            Self.candidate(2, isEngaged: true),
            Self.candidate(3, hasPackage: true),
            Self.candidate(4),
            Self.candidate(5, isDead: true, isHostile: true)
        ])
        #expect(observers.map(\.key) == [1, 2, 3].map {
            ReferenceKey.plugin(name: "perception.esm", objectID: $0)
        })
    }

    @Test func noRuntimeRunsWithoutSettings() {
        let coordinator = PerceptionCoordinator(world: FakePerceptionSessionWorld(), settings: nil)
        #expect(coordinator.runtime == nil)
        #expect(coordinator.perceptionLines(for: PerceptionFixture.guardKey).isEmpty)
    }

    @Test func thePassRunsOverTheFilteredRoster() throws {
        let world = FakePerceptionSessionWorld()
        world.candidates = [
            PerceptionCandidate(
                observer: PerceptionFixture.observer(),
                isDead: false,
                isHostile: true,
                isEngaged: false,
                hasPackage: false
            ),
            Self.candidate(9)
        ]
        world.targets = [PerceptionFixture.target(feet: SIMD3(200, 0, 0))]
        let coordinator = PerceptionCoordinator(world: world, settings: .synthetic)

        for _ in 0 ..< 60 {
            _ = coordinator.advance(by: PerceptionRuntime.fixedStepSeconds)
        }

        let runtime = try #require(coordinator.runtime)
        #expect(runtime.observers.map(\.key) == [PerceptionFixture.guardKey])
        #expect(!coordinator.perceptionLines(for: PerceptionFixture.guardKey).isEmpty)
        #expect(coordinator.perceptionBand(of: PerceptionFixture.guardKey) != nil)
        #expect(coordinator.perceptionBand(of: .player) == nil)
    }

    /// A far observer is built again only 5 times a second, but at once when it is asked.
    @Test func anAskedFarObserverIsBuiltAgainInTheNextStep() {
        let world = FakePerceptionSessionWorld()
        world.targets = [PerceptionFixture.target(feet: .zero)]
        let coordinator = PerceptionCoordinator(world: world, settings: .synthetic)
        func stepsThatSawTheMove(isAsked: Bool) -> Int {
            (1 ... 10).count { step in
                let feet = SIMD3<Float>(9000 + Float(step), 0, 0)
                world.candidates = [PerceptionCandidate(
                    observer: PerceptionFixture.observer(feet: feet),
                    isDead: false, isHostile: true, isEngaged: false, hasPackage: false
                )]
                if isAsked {
                    coordinator.detectAgain(PerceptionFixture.guardKey)
                }
                _ = coordinator.advance(by: PerceptionRuntime.fixedStepSeconds)
                return coordinator.runtime?.observers.first?.feet == feet
            }
        }
        #expect(stepsThatSawTheMove(isAsked: false) < 10)
        #expect(stepsThatSawTheMove(isAsked: true) == 10)
    }

    /// The guard behind the wall is off the meter, so it trains nothing outside combat.
    @Test(arguments: [(false, 0), (true, 1)])
    func anObserverOffTheStealthMeterTrainsNoSneakOutsideCombat(
        inCombat: Bool, sneakers: Int
    ) throws {
        let world = FakePerceptionSessionWorld()
        var watcher = Self.candidate(1).observer
        watcher.isOffStealthMeter = true
        world.candidates = [PerceptionCandidate(
            observer: watcher, isDead: false, isHostile: true, isEngaged: false, hasPackage: false
        )]
        var player = PerceptionFixture.target(
            feet: SIMD3(-300, 0, 0), gait: nil, isSneaking: true
        )
        player.isInCombat = inCombat
        world.targets = [player]
        let coordinator = PerceptionCoordinator(world: world, settings: .synthetic)
        _ = coordinator.advance(by: PerceptionRuntime.fixedStepSeconds)
        #expect(try #require(coordinator.runtime).hiddenSneakers().count == sneakers)
    }

    /// One second crouched behind a near guard: `fSkillUsageSneakPerSecond` uses.
    @Test(arguments: [
        (SIMD3<Float>(-300, 0, 0), true, Float(0.625)),
        (SIMD3<Float>(-300, 0, 0), false, Float(0)),
        (SIMD3<Float>(-2000, 0, 0), true, Float(0))
    ])
    func hidingNearAnObserverTrainsSneak(
        feet: SIMD3<Float>, isSneaking: Bool, expected: Float
    ) {
        let world = FakePerceptionSessionWorld()
        world.candidates = [Self.candidate(1, isHostile: true)]
        world.targets = [
            PerceptionFixture.target(feet: feet, gait: nil, isSneaking: isSneaking)
        ]
        let coordinator = PerceptionCoordinator(world: world, settings: .synthetic)
        var uses: Float = 0
        for _ in 0 ..< 60 {
            for case let .reportSneakSkillUse(amount, _) in coordinator.advance(
                by: PerceptionRuntime.fixedStepSeconds
            ) {
                uses += amount
            }
        }
        #expect(abs(uses - expected) < 0.02)
    }
}
